//! Bounded iAP2 link, control messages and accessory proof shared by SPP and encrypted Wi-Fi.
use crate::{
    certificate::{self, Key},
    checksum, word, Link, DETECT,
};
use rand_core::{OsRng, RngCore};
use std::{collections::VecDeque, net::IpAddr, time::Instant};
type R<T> = Result<T, String>;
pub type Params<'a> = Vec<(u16, &'a [u8])>;
pub fn fields(mut b: &[u8]) -> R<Params<'_>> {
    let mut result = vec![];
    while !b.is_empty() {
        if b.len() < 4 || result.len() >= 256 {
            return Err("parameters".into());
        }
        let n = word(b);
        if n < 4 || n > b.len() {
            return Err("length".into());
        }
        result.push((word(&b[2..]) as u16, &b[4..n]));
        b = &b[n..]
    }
    Ok(result)
}
fn get<'a>(f: &Params<'a>, id: u16) -> R<Option<&'a [u8]>> {
    let mut values = f.iter().filter(|p| p.0 == id);
    let first = values.next().map(|p| p.1);
    if values.next().is_some() {
        return Err("duplicate".into());
    }
    Ok(first)
}
fn text(b: &[u8]) -> R<String> {
    let s = std::str::from_utf8(b)
        .map_err(|_| "UTF8")?
        .trim_end_matches('\0');
    if s.is_empty() || s.chars().any(char::is_control) {
        return Err("invalid text".into());
    }
    Ok(s.into())
}
fn param(id: u16, data: &[u8]) -> Vec<u8> {
    let mut b = ((data.len() + 4) as u16).to_be_bytes().to_vec();
    b.extend(id.to_be_bytes());
    b.extend(data);
    b
}
fn string(id: u16, v: &str) -> Vec<u8> {
    param(id, format!("{v}\0").as_bytes())
}
fn field0(b: &[u8]) -> R<&[u8]> {
    match fields(b)?.as_slice() {
        [(0, v)] if !v.is_empty() => Ok(*v),
        _ => Err("proof parameter".into()),
    }
}
fn identification(b: &[u8]) -> R<()> {
    if b.is_empty() {
        return Err("identification".into());
    }
    let f = fields(b).map_err(|_| "identification")?;
    for k in [6, 7] {
        if get(&f, k)
            .map_err(|_| "message list")?
            .is_some_and(|v| v.len() % 2 != 0)
        {
            return Err("message list".into());
        }
    }
    Ok(())
}
#[derive(Default)]
pub struct Route {
    pub wifi: Option<(String, String, u8)>,
    pub id: Option<String>,
    pub port: Option<u16>,
    pub peer: Option<IpAddr>,
    pub key: Option<[u8; 32]>,
}
impl Route {
    fn credentials(&mut self, f: &Params, legacy: bool) -> R<()> {
        let offset = if legacy { 1 } else { 0 };
        let ssid = text(get(f, offset)?.ok_or("SSID")?)?;
        let psk = text(get(f, offset + 1)?.ok_or("PSK")?)?;
        let security = get(f, if legacy { 3 } else { 4 })?.ok_or("security")?;
        if !matches!(security, [2] | [3] | [4]) || ssid.len() > 32 || !(8..=63).contains(&psk.len())
        {
            return Err("unsupported network".into());
        }
        let value = (ssid, psk, security[0]);
        if self.wifi.as_ref().is_some_and(|old| old != &value) {
            return Err("network changed".into());
        }
        self.wifi = Some(value);
        Ok(())
    }
    fn endpoint(&mut self, b: &[u8]) -> R<()> {
        let f = fields(b)?;
        if self.id.is_some() {
            let mut repeated = Self::default();
            repeated.endpoint(b)?;
            if self.id != repeated.id
                || self.key != repeated.key
                || self.port != repeated.port
                || self.peer != repeated.peer
                || repeated
                    .wifi
                    .as_ref()
                    .is_some_and(|v| Some(v) != self.wifi.as_ref())
            {
                return Err("endpoint conflict".into());
            }
            return Ok(());
        }
        if get(&f, 8)?.is_some_and(|v| v != [0]) {
            return Err("unsupported session".into());
        }
        self.id = Some(text(get(&f, 3)?.ok_or("receiver ID")?)?);
        if let Some(v) = get(&f, 2)? {
            let n = match v.len() {
                2 => word(v),
                4 => u32::from_be_bytes(v.try_into().unwrap()) as usize,
                _ => return Err("port".into()),
            };
            if n == 0 || n > 65535 {
                return Err("port".into());
            }
            self.port = Some(n as u16)
        }
        if let Some(v) = get(&f, 4)? {
            let s = text(v)?;
            if s.len() != 64 || !s.is_ascii() {
                return Err("receiver key".into());
            }
            let mut key = [0; 32];
            for (i, byte) in key.iter_mut().enumerate() {
                *byte = u8::from_str_radix(&s[i * 2..i * 2 + 2], 16).map_err(|_| "receiver key")?
            }
            self.key = Some(key)
        }
        if let Some(group) = get(&f, 1)? {
            let nested = fields(group)?;
            let legacy = nested.iter().any(|(id, v)| *id == 3 && v.len() == 1);
            if get(&nested, if legacy { 1 } else { 0 })?.is_some() {
                self.credentials(&nested, legacy)?
            }
            for (id, raw) in nested {
                if id >= 5 || !legacy && id == 3 {
                    if let Some(ip) = text(raw).ok().and_then(|s| s.parse::<IpAddr>().ok()) {
                        if matches!(ip,IpAddr::V6(v) if !v.is_unicast_link_local()) {
                            continue;
                        }
                        if self.peer.is_none() || ip.is_ipv6() {
                            self.peer = Some(ip)
                        }
                    }
                }
            }
        }
        Ok(())
    }
}
#[derive(Clone, Copy, PartialEq)]
enum Phase {
    Syn,
    Identification,
    Certificate,
    Challenge,
    Accepted,
    Ready,
}
struct Packet {
    bytes: Vec<u8>,
    event: u16,
}
pub struct Protocol {
    phase: Phase,
    raw: Vec<u8>,
    control: Vec<u8>,
    queue: VecDeque<Packet>,
    sending: Option<Packet>,
    channel: u8,
    seq: u8,
    ack: u8,
    max: usize,
    syn_written: bool,
    written_seq: u8,
    outstanding: u8,
    window: u8,
    detect_sent: bool,
    identified: bool,
    key: Option<Key>,
    challenge: Vec<u8>,
    sent: Option<Instant>,
    serial: bool,
    pub route: Route,
    expected: Option<[u8; 32]>,
    local: String,
    id9: bool,
    uuid: String,
    last_write: Instant,
    idle_ms: u128,
    identification_requested: bool,
    deferred_identifications: u8,
    deadline: Instant,
    link: Option<Link>,
}
impl Protocol {
    pub fn new(expected: Option<[u8; 32]>, local: String, id9: bool, uuid: String) -> Self {
        let p = Self {
            phase: Phase::Syn,
            raw: vec![],
            control: vec![],
            queue: VecDeque::new(),
            sending: None,
            channel: 0,
            seq: 0,
            ack: 0,
            max: 0,
            syn_written: false,
            written_seq: 0,
            outstanding: 0,
            window: 1,
            detect_sent: false,
            identified: false,
            key: None,
            challenge: vec![],
            sent: None,
            serial: false,
            route: Route::default(),
            expected,
            local,
            id9,
            uuid,
            last_write: Instant::now(),
            idle_ms: 1000,
            identification_requested: false,
            deferred_identifications: 0,
            deadline: Instant::now(),
            link: None,
        };
        p
    }
    pub fn startup(&mut self) -> R<()> {
        if self.phase == Phase::Syn
            && self.link.is_none()
            && self.raw.is_empty()
            && self.queue.is_empty()
        {
            self.enqueue(DETECT.to_vec(), 0)?
        }
        Ok(())
    }
    pub fn begin(&mut self, syn: &[u8], reply: &[u8]) -> R<()> {
        let desc = syn[19..syn.len() - 1]
            .chunks_exact(3)
            .find(|d| d[1] == 0)
            .ok_or("control")?;
        self.channel = desc[0];
        self.seq = reply[5];
        self.written_seq = self.seq;
        self.window = syn[10];
        self.idle_ms = word(&syn[15..]).clamp(100, 10_000) as u128;
        self.ack = syn[5];
        self.max = word(&syn[11..]) - 10;
        if desc[2] == 1 {
            self.phase = Phase::Certificate;
            self.message(0xaa00, &[])
        } else {
            self.phase = Phase::Identification;
            self.message(0x1d00, &[])
        }
    }
    // Only RFCOMM uses this clock. Never consume a sequence number or
    // claim unsent data when keeping a quiet, negotiated link alive.
    pub fn idle(&mut self) -> R<()> {
        if self.sent.is_some_and(|t| t.elapsed().as_secs() >= 6) {
            return Err("challenge".into());
        }
        if !self.ready() && self.deadline.elapsed().as_secs() >= 40 {
            return Err("link timeout".into());
        }
        if self.expected.is_none() && self.last_write.elapsed().as_millis() >= self.idle_ms {
            self.packet(&[], 0)?;
        }
        Ok(())
    }
    fn enqueue(&mut self, data: Vec<u8>, event: u16) -> R<()> {
        if self.queue.len() >= 64 {
            return Err("queue".into());
        }
        self.queue.push_back(Packet { bytes: data, event });
        Ok(())
    }
    fn packet(&mut self, data: &[u8], event: u16) -> R<()> {
        let has = !data.is_empty();
        if has {
            self.seq = self.seq.wrapping_add(1)
        }
        let mut v = vec![255, 90];
        v.extend(((9 + data.len() + usize::from(has)) as u16).to_be_bytes());
        v.extend([64, self.seq, self.ack, if has { self.channel } else { 0 }]);
        v.push(checksum(&v));
        if has {
            v.extend(data);
            v.push(checksum(data))
        }
        // Never stall an inbound link ACK behind an unsent data frame when the peer window is full.
        if !has && self.outstanding >= self.window {
            v[5] = self.written_seq;
            v[8] = checksum(&v[..8]);
            if self.queue.len() >= 64 {
                return Err("queue".into());
            }
            if self.queue.front().is_some_and(|p| p.bytes.len() == 9) {
                self.queue.pop_front();
            }
            self.queue.push_front(Packet { bytes: v, event });
            return Ok(());
        }
        self.enqueue(v, event)
    }
    fn message(&mut self, id: u16, body: &[u8]) -> R<()> {
        let mut b = vec![64, 64];
        b.extend(((body.len() + 6) as u16).to_be_bytes());
        b.extend(id.to_be_bytes());
        b.extend(body);
        for part in b.chunks(self.max) {
            self.packet(part, 0)?
        }
        self.queue.back_mut().ok_or("queue")?.event = id;
        Ok(())
    }
    pub fn tx(&mut self) -> R<Option<Vec<u8>>> {
        if self.sending.is_some() {
            return Err("pending".into());
        }
        if self.outstanding >= self.window
            && self
                .queue
                .front()
                .is_some_and(|p| p.bytes.len() > 10 && p.bytes[4] == 64)
        {
            return Ok(None);
        }
        self.sending = self.queue.pop_front();
        if let Some(p) = self.sending.as_mut() {
            if p.bytes.len() >= 9 && p.bytes[4] == 64 {
                p.bytes[6] = self.ack;
                p.bytes[8] = checksum(&p.bytes[..8]);
            }
        }
        Ok(self.sending.as_ref().map(|p| p.bytes.clone()))
    }
    pub fn written(&mut self, bytes: &[u8]) -> R<()> {
        let p = self.sending.take().ok_or("write")?;
        if p.bytes != bytes {
            return Err("write mismatch".into());
        }
        self.last_write = Instant::now();
        if bytes == DETECT {
            self.detect_sent = true
        } else if bytes[4] == 192 {
            self.syn_written = self
                .link
                .as_ref()
                .and_then(|l| l.offer.as_ref())
                .is_some_and(|o| o.reply == bytes)
        } else if bytes.len() > 10 {
            self.written_seq = bytes[5];
            self.outstanding += 1
        }
        match p.event {
            0x1d00 => self.identification_requested = true,
            0xaa02 => self.sent = Some(Instant::now()),
            0xaa05 => {
                // Unsolicited identification updates are acknowledged only
                // after the challenge succeeds. They never satisfy 1D00.
                while self.deferred_identifications > 0 {
                    self.message(0x1d02, &[])?;
                    self.deferred_identifications -= 1;
                }
                if !self.identified {
                    self.phase = Phase::Identification;
                    self.message(0x1d00, &[])?
                } else {
                    self.activate()?
                }
            }
            0x1d02
                if self.phase == Phase::Identification
                    && self.identified
                    && self.identification_requested
                    && self.key.is_some()
                    && self.challenge.is_empty() =>
            {
                self.activate()?
            }
            _ => (),
        }
        Ok(())
    }
    fn activate(&mut self) -> R<()> {
        self.phase = Phase::Ready;
        if self.expected.is_some() {
            return Ok(());
        }
        if !self.id9 {
            self.message(0x4e0c, &string(0, &self.uuid))?;
            self.message(0x4e0d, &param(0, &[1]))?;
            self.message(0x4e09, &string(0, "HarmonyPlay"))?;
            self.message(0x5702, &[])?;
        }
        let mut wireless = param(0, &[1]);
        wireless.extend(string(1, &self.local));
        self.message(0x4300, &param(1, &wireless))
    }
    pub fn drained(&self) -> bool {
        self.queue.is_empty() && self.sending.is_none()
    }
    pub fn ready(&self) -> bool {
        self.phase == Phase::Ready
            && self.identified
            && self.key.is_some()
            && self.challenge.is_empty()
    }
    pub fn fingerprint(&self) -> R<[u8; 32]> {
        if !self.ready() {
            return Err("proof missing".into());
        }
        Ok(self.key.as_ref().ok_or("key")?.fingerprint())
    }
    fn handle(&mut self, id: u16, b: &[u8]) -> R<()> {
        match (self.phase, id) {
            (Phase::Identification, 0x1d01) if !self.identified => {
                // A coalesced unsolicited update cannot answer an unsent 1D00.
                if !self.identification_requested {
                    return Ok(());
                }
                identification(b)?;
                self.identified = true;
                self.message(0x1d02, &[])?;
                if self.key.is_none() {
                    self.phase = Phase::Certificate;
                    self.message(0xaa00, &[])?
                }
            }
            (Phase::Certificate | Phase::Challenge | Phase::Accepted, 0x1d01) => {
                identification(b)?;
                if self.deferred_identifications >= 4 {
                    return Err("identification".into());
                }
                self.deferred_identifications += 1;
            }
            (Phase::Ready, 0x1d01) => {
                identification(b)?;
                self.message(0x1d02, &[])?;
            }
            (_, 0x1d03) => return Err("identification".into()),
            (Phase::Certificate, 0xaa06) if !self.serial => {
                self.serial = true;
                self.message(0xaa00, &[])?
            }
            (Phase::Certificate, 0xaa01) => {
                let key = certificate::verify(field0(b)?).ok_or("certificate")?;
                if self
                    .expected
                    .is_some_and(|expected| key.fingerprint() != expected)
                {
                    return Err("different accessory".into());
                }
                self.challenge.resize(key.challenge_len(), 0);
                OsRng
                    .try_fill_bytes(&mut self.challenge)
                    .map_err(|_| "entropy")?;
                self.key = Some(key);
                self.phase = Phase::Challenge;
                self.message(0xaa02, &param(0, &self.challenge))?
            }
            (Phase::Challenge, 0xaa03) => {
                if self.sent.take().is_none_or(|t| t.elapsed().as_secs() >= 6)
                    || !self
                        .key
                        .as_ref()
                        .ok_or("key")?
                        .verify(&self.challenge, field0(b)?)
                {
                    return Err("challenge".into());
                }
                self.challenge.clear();
                self.phase = Phase::Accepted;
                self.message(0xaa05, &[])?
            }
            (Phase::Ready, 0x5703) if self.expected.is_none() => {
                self.route.credentials(&fields(b)?, true)?
            }
            (Phase::Ready, 0x4301) if self.expected.is_none() => self.route.endpoint(b)?,
            (_, 0xaa00..=0xaa06 | 0x1d00..=0x1d03 | 0x5703 | 0x4301) => {
                return Err("unexpected proof or endpoint".into())
            }
            _ => (),
        }
        Ok(())
    }
    pub fn receive(&mut self, b: &[u8]) -> R<()> {
        if self.raw.len() + b.len() > 131072
            || (!self.ready() && self.deadline.elapsed().as_secs() > 40)
        {
            return Err("link timeout".into());
        }
        self.raw.extend(b);
        loop {
            if self.raw.starts_with(DETECT) {
                self.raw.drain(..DETECT.len());
                if self.phase != Phase::Syn {
                    return Err("link reset".into());
                }
                if !self.detect_sent && self.queue.is_empty() {
                    self.enqueue(DETECT.to_vec(), 0)?
                }
                continue;
            }
            if self.raw.len() < 9 {
                break;
            }
            let n = word(&self.raw[2..]);
            if self.raw[..2] != [255, 90] || n < 9 || n == 10 || checksum(&self.raw[..9]) != 0 {
                return Err("header".into());
            }
            if self.raw.len() < n {
                break;
            }
            let f: Vec<_> = self.raw.drain(..n).collect();
            if checksum(&f[9..]) != 0 {
                return Err("checksum".into());
            }
            if self.phase == Phase::Syn {
                if f[4] == 128 && n > 10 {
                    let mut link = self.link.take().unwrap_or_else(|| Link {
                        generation: 1,
                        pending: vec![],
                        offer: None,
                        sequence: OsRng.next_u32() as u8,
                        last_echo: None,
                        written: false,
                        ack: vec![],
                    });
                    let repeated = link.offer.as_ref().is_some_and(|o| o.bytes == f);
                    let mut reply = link.syn(&f).map_err(|_| "syn")?;
                    reply[10] = 32;
                    let end = reply.len() - 1;
                    reply[end] = checksum(&reply[9..end]);
                    link.offer.as_mut().ok_or("syn")?.reply = reply.clone();
                    if !repeated {
                        self.syn_written = false;
                    }
                    // Coalesce queued retries. Only an actual write of this
                    // exact offer can arm the acknowledgement check.
                    self.queue
                        .retain(|p| p.bytes.len() < 9 || p.bytes[4] != 192);
                    self.enqueue(reply, 0)?;
                    self.link = Some(link);
                    continue;
                }
                if !self.syn_written {
                    return Err("early SYN acknowledgement".into());
                }
                let link = self.link.take().ok_or("syn")?;
                let offer = link.offer.ok_or("syn")?;
                if self.id9 && self.expected.is_some() && f[4] == 192 {
                    // IDC23 may finish Wi-Fi negotiation with SYN|ACK.
                    // Match the entire session table and both sequence numbers.
                    if f[7] != 0
                        || f[6] != offer.reply[5]
                        || f[5] != offer.bytes[5].wrapping_add(1)
                        || n != offer.reply.len()
                        || f[19..n - 1] != offer.reply[19..n - 1]
                        || f[9] != 1
                        || !(1..=127).contains(&f[10])
                        || word(&f[11..]) < n.max(24)
                    {
                        return Err("ack".into());
                    }
                    self.queue
                        .retain(|p| p.bytes.len() < 9 || p.bytes[4] != 192);
                    self.begin(&offer.bytes, &offer.reply)?;
                    self.ack = f[5];
                    let mut ack = vec![255, 90, 0, 9, 64, self.written_seq, self.ack, 0];
                    ack.push(checksum(&ack));
                    self.queue.push_front(Packet {
                        bytes: ack,
                        event: 0,
                    });
                    continue;
                }
                if f[4] != 64
                    || f[6] != offer.reply[5]
                    || f[5] != offer.bytes[5].wrapping_add(u8::from(n > 9))
                    || n == 9 && f[7] != 0
                {
                    return Err("ack".into());
                }
                self.queue
                    .retain(|p| p.bytes.len() < 9 || p.bytes[4] != 192);
                self.begin(&offer.bytes, &offer.reply)?;
            }
            if f[4] != 64 {
                return Err("link retired".into());
            }
            // Cumulative ACKs may retire only bytes that have actually been written.
            let distance = self.written_seq.wrapping_sub(f[6]);
            if distance > 127 {
                return Err("ack ahead of write".into());
            }
            self.outstanding = self.outstanding.min(distance);
            if n == 9 {
                if f[7] != 0 {
                    return Err("ack channel".into());
                }
                continue;
            }
            if f[7] != self.channel {
                return Err("wrong channel".into());
            }
            if f[5] == self.ack {
                self.packet(&[], 0)?;
                continue;
            }
            if f[5] != self.ack.wrapping_add(1) {
                return Err("sequence".into());
            }
            self.ack = f[5];
            self.packet(&[], 0)?;
            self.control.extend(&f[9..n - 1]);
            while self.control.len() >= 6 {
                let size = word(&self.control[2..]);
                if self.control[..2] != [64, 64] || size < 6 {
                    return Err("CSM".into());
                }
                if self.control.len() < size {
                    break;
                }
                let c: Vec<_> = self.control.drain(..size).collect();
                self.handle(word(&c[4..]) as u16, &c[6..])?
            }
        }
        Ok(())
    }
}
