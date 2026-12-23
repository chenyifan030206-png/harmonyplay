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
struct Flight {
    wire: Vec<u8>,
    sent: Instant,
    retries: u8,
    gap: bool,
    expedited: bool,
}
#[path = "bt_business.rs"]
mod bt_business;
pub struct Protocol {
    business: bt_business::Business,
    flights: VecDeque<Flight>,
    gaps: Vec<Vec<u8>>,
    gap_at: Option<Instant>,
    retry_ms: u128,
    retry_limit: u8,
    replay: bool,
    epoch: u8,
    origin: Vec<u8>,
    sealed: bool,
    pub events: VecDeque<u8>,
    legacy_since: Option<Instant>,
    ask_legacy: bool,
    ask_new: bool,
    probes: u32,
    last_probe: Instant,
    phase: Phase,
    raw: Vec<u8>,
    event_raw: Vec<u8>,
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
    clock_started: bool,
    deadline: Instant,
    link: Option<Link>,
}
impl Protocol {
    pub fn new(expected: Option<[u8; 32]>, local: String, id9: bool, uuid: String) -> Self {
        let p = Self {
            business: Default::default(),
            flights: VecDeque::new(),
            gaps: vec![],
            gap_at: None,
            retry_ms: 4000,
            retry_limit: 0,
            replay: false,
            epoch: 0,
            origin: vec![],
            sealed: false,
            events: VecDeque::new(),
            legacy_since: None,
            ask_legacy: false,
            ask_new: false,
            probes: 0,
            last_probe: Instant::now(),
            phase: Phase::Syn,
            raw: vec![],
            event_raw: vec![],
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
            clock_started: false,
            deadline: Instant::now(),
            link: None,
        };
        p
    }
    fn start_clock(&mut self) {
        if !self.clock_started {
            self.deadline = Instant::now();
            self.clock_started = true;
        }
    }
    pub fn startup(&mut self) -> R<()> {
        self.start_clock();
        if self.phase == Phase::Syn
            && self.link.is_none()
            && self.raw.is_empty()
            && self.event_raw.is_empty()
            && self.queue.is_empty()
        {
            self.enqueue(DETECT.to_vec(), 0)?
        }
        Ok(())
    }
    pub fn begin(&mut self, syn: &[u8], reply: &[u8]) -> R<()> {
        self.start_clock();
        let desc = syn[19..syn.len() - 1]
            .chunks_exact(3)
            .find(|d| d[1] == 0)
            .ok_or("control")?;
        self.channel = desc[0];
        self.seq = reply[5];
        self.written_seq = self.seq;
        self.origin = syn.to_vec();
        self.mark(if desc[2] == 1 { 25 } else { 26 });
        self.retry_limit = syn[17];
        self.retry_ms = match word(&syn[13..]) {
            0 => 4000,
            n => n as u128,
        };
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
        if self.phase == Phase::Syn {
            return Ok(());
        }
        if self.expected.is_none()
            && self.last_write.elapsed().as_millis() >= self.idle_ms
            && self.gaps.is_empty()
        {
            self.packet(&[], 0)?;
        }
        Ok(())
    }
    pub fn replaying(&self) -> bool {
        self.replay
    }
    pub fn seal(&mut self) {
        self.sealed = true;
    }
    pub fn legacy_ready(&self) -> bool {
        self.legacy_since
            .is_some_and(|at| at.elapsed().as_secs() >= 3)
            && self.route.id.is_none()
    }
    fn mark(&mut self, e: u8) {
        if self.events.len() < 32 {
            self.events.push_back(e)
        }
    }
    fn restart(&mut self) -> R<()> {
        if self.sealed {
            return Err("transport changed".into());
        }
        if self.epoch >= 4 {
            return Err("restart limit".into());
        }
        let mut fresh = Self::new(
            self.expected,
            self.local.clone(),
            self.id9,
            self.uuid.clone(),
        );
        fresh.epoch = self.epoch + 1;
        fresh.deadline = self.deadline;
        fresh.clock_started = true;
        fresh.raw = std::mem::take(&mut self.raw);
        fresh.events = std::mem::take(&mut self.events);
        fresh.mark(5);
        *self = fresh;
        Ok(())
    }
    fn declarations(&mut self, b: &[u8]) -> R<()> {
        identification(b)?;
        if self.expected.is_none() {
            self.business.identify(b, self.id9)?;
        }
        let f = fields(b)?;
        let list = get(&f, 7)?.unwrap_or_default();
        self.ask_legacy = list.chunks_exact(2).any(|s| word(s) == 0x5702);
        self.ask_new = list.chunks_exact(2).any(|s| word(s) == 0x4300);
        Ok(())
    }
    fn probe(&mut self) -> R<()> {
        if self.expected.is_some()
            || self.sealed
            || !self.ready()
            || !self.queue.is_empty()
            || !self.control.is_empty()
            || !self.raw.is_empty()
            || self.last_probe.elapsed().as_secs() < if self.probes < 12 { 5 } else { 30 }
        {
            return Ok(());
        }
        self.last_probe = Instant::now();
        self.probes = self.probes.saturating_add(1);
        if self.probes <= 6 {
            self.open_ea()?;
        }
        if self.ask_legacy && self.route.wifi.is_none() {
            self.message(0x5702, &[])?;
            self.mark(6);
        }
        if self.ask_new && self.route.id.is_none() {
            self.availability()?;
            self.mark(7);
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
        if self.gap_at.is_some_and(|at| {
            at.elapsed().as_millis()
                >= if self.retry_limit == 0 {
                    100
                } else {
                    self.retry_ms * (self.retry_limit as u128 + 1)
                }
        }) {
            return Err("sequence".into());
        }
        if self.sent.is_some_and(|at| at.elapsed().as_secs() >= 6) {
            return Err("challenge".into());
        }
        self.probe()?;
        if self.phase == Phase::Syn && self.syn_written && self.queue.is_empty() {
            if let Some(offer) = self.link.as_mut().and_then(|l| l.offer.as_mut()) {
                if offer.due().map_err(|_| "retry limit")? {
                    let bytes = offer.reply.clone();
                    self.enqueue(bytes, 0)?;
                    self.mark(8);
                }
            }
        }
        if self.retry_limit > 0 {
            if let Some(f) = self
                .flights
                .iter_mut()
                .find(|f| f.gap || f.sent.elapsed().as_millis() >= self.retry_ms)
            {
                if f.retries >= self.retry_limit {
                    return Err("retry limit".into());
                }
                let bytes = f.wire.clone();
                let gap = f.gap;
                self.sending = Some(Packet {
                    bytes: bytes.clone(),
                    event: 0,
                });
                self.replay = true;
                self.mark(if gap { 10 } else { 9 });
                return Ok(Some(bytes));
            }
        }
        if self.outstanding >= self.window
            && self
                .queue
                .front()
                .is_some_and(|p| p.bytes.len() > 10 && p.bytes[4] == 64)
        {
            // The window may have filled *after* a multi-fragment
            // response and its bare ACK were enqueued. Do not advertise
            // the reserved sequence number of an unsent fragment.
            let Some(i) = self
                .queue
                .iter()
                .position(|p| p.bytes.len() == 9 && p.bytes[4] == 64)
            else {
                return Ok(None);
            };
            let mut ack = self.queue.remove(i).ok_or("queue")?;
            ack.bytes[5] = self.written_seq;
            self.queue.push_front(ack);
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
        if self.replay {
            self.replay = false;
            let f = self
                .flights
                .iter_mut()
                .find(|f| f.wire[5] == bytes[5])
                .ok_or("stale retry")?;
            f.sent = self.last_write;
            f.retries += 1;
            f.gap = false;
            return Ok(());
        }
        if bytes == DETECT {
            self.detect_sent = true
        } else if bytes[4] == 192 {
            if let Some(offer) = self.link.as_mut().and_then(|l| l.offer.as_mut()) {
                if offer.reply == bytes {
                    offer.sent = Some(self.last_write)
                }
            }
            self.syn_written = self
                .link
                .as_ref()
                .and_then(|l| l.offer.as_ref())
                .is_some_and(|o| o.reply == bytes)
        } else if bytes.len() > 10 && bytes[4] == 64 {
            if self.retry_limit > 0 {
                self.flights.push_back(Flight {
                    wire: p.bytes,
                    sent: self.last_write,
                    retries: 0,
                    gap: false,
                    expedited: false,
                });
            }
            self.written_seq = bytes[5];
            self.outstanding += 1
        }
        match p.event {
            0x1d00 => {
                self.identification_requested = true;
                self.mark(21);
            }
            0xaa00 => self.mark(22),
            0xaa02 => {
                self.sent = Some(Instant::now());
                self.mark(23);
            }
            0xaa05 => {
                self.mark(24);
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
    fn open_ea(&mut self) -> R<()> {
        if let Some(body) = self.business.open() {
            self.message(0xea00, &body)?;
        }
        Ok(())
    }
    pub fn business_update(&mut self, status: u8) -> R<()> {
        if self.ready() && self.sealed && self.queue.is_empty() && self.outstanding < self.window {
            if let Some((id, body)) = self.business.update(status) {
                self.message(id, &body)?;
            }
        }
        Ok(())
    }
    fn activate(&mut self) -> R<()> {
        self.phase = Phase::Ready;
        if self.expected.is_some() {
            return Ok(());
        }
        self.last_probe = Instant::now();
        if !self.id9 {
            self.open_ea()?;
            self.message(0x4e0c, &string(0, &self.uuid))?;
            self.message(0x4e0d, &param(0, &[1]))?;
            self.message(0x4e09, &string(0, "HarmonyPlay"))?;
            self.message(0x5702, &[])?;
        }
        if self.id9 && self.ask_legacy && !self.ask_new {
            return self.message(0x5702, &[]);
        }
        self.availability()
    }
    fn availability(&mut self) -> R<()> {
        let mut wireless = param(0, &[1]);
        wireless.extend(string(1, &self.local));
        self.message(0x4300, &param(1, &wireless))
    }
    pub fn drained(&self) -> bool {
        self.queue.is_empty()
            && self.sending.is_none()
            && self.gaps.is_empty()
            && self.control.is_empty()
            && self.raw.is_empty()
            && self.event_raw.is_empty()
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
                self.declarations(b)?;
                self.mark(11);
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
                let old = (self.ask_legacy, self.ask_new);
                self.declarations(b)?;
                if old != (self.ask_legacy, self.ask_new) {
                    self.probes = 0;
                    self.last_probe = Instant::now()
                        .checked_sub(std::time::Duration::from_secs(5))
                        .unwrap_or_else(Instant::now);
                }
                self.mark(12);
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
                self.mark(13);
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
                self.mark(14);
                self.challenge.clear();
                self.phase = Phase::Accepted;
                self.message(0xaa05, &[])?
            }
            (_, 0xea03 | 0x5000 | 0x5002 | 0x5200 | 0x5203)
                if self.expected.is_none() && self.identified =>
            {
                if let Some(event) = self.business.receive(id, b) {
                    self.mark(event)
                }
            }
            (Phase::Ready, 0x5703) if self.expected.is_none() => {
                self.route.credentials(&fields(b)?, true)?;
                if self.legacy_since.is_none() {
                    self.legacy_since = Some(Instant::now());
                    self.mark(15);
                }
            }
            (Phase::Ready, 0x4301) if self.expected.is_none() => {
                self.route.endpoint(b)?;
                self.mark(16);
            }
            (_, 0xaa00..=0xaa06 | 0x1d00..=0x1d03 | 0x5703 | 0x4301) => {
                return Err("unexpected proof or endpoint".into())
            }
            _ => (),
        }
        Ok(())
    }
    pub fn epoch(&self) -> u8 {
        self.epoch
    }
    // RTSP control and event requests are two ordered streams. A reply
    // is a third, self-contained source. Only fully framed packets share
    // the link state machine. restart() drops the other stream's prefix.
    pub fn ingress(&mut self, event: bool, reply: Option<u8>, bytes: &[u8]) -> R<()> {
        if let Some(epoch) = reply {
            if self.epoch != epoch {
                return Ok(());
            }
            if !crate::rtsp::valid_link_payload(bytes) {
                return Err("header".into());
            }
            let saved = std::mem::take(&mut self.raw);
            self.receive(bytes)?;
            if !self.raw.is_empty() {
                return Err("header".into());
            }
            if self.epoch == epoch {
                self.raw = saved;
            }
            return Ok(());
        }
        if !event {
            return self.receive(bytes);
        }
        std::mem::swap(&mut self.raw, &mut self.event_raw);
        let result = self.receive(bytes);
        std::mem::swap(&mut self.raw, &mut self.event_raw);
        result
    }
    pub fn receive(&mut self, b: &[u8]) -> R<()> {
        self.start_clock();
        if self.raw.len() + self.event_raw.len() + b.len() > 131072
            || (!self.ready() && self.deadline.elapsed().as_secs() > 40)
        {
            return Err("link timeout".into());
        }
        self.raw.extend(b);
        loop {
            if self.raw.starts_with(DETECT) {
                self.raw.drain(..DETECT.len());
                if self.phase != Phase::Syn {
                    self.restart()?;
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
            if self.phase != Phase::Syn && f[4] == 128 && n > 10 {
                if f == self.origin {
                    continue;
                }
                self.restart()?;
            }
            if f[4] == 0x10 && f[7] == 0 && n == 9 {
                if self.expected.is_none() {
                    return Err("peer reset".into());
                }
                self.restart()?;
                continue;
            }
            if self.phase == Phase::Syn && self.epoch > 0 && self.link.is_none() && f[4] == 64 {
                // Discard stale ACKs between reset and a fresh SYN.
                continue;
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
                        before_write: 0,
                        ack: vec![],
                    });
                    let repeated = link.offer.as_ref().is_some_and(|o| o.bytes == f);
                    let mut reply = link.syn(&f).map_err(|_| "syn")?;
                    if self.expected.is_some() {
                        reply[10] = 32;
                    }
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
            let eack = f[4] == 0x60 && n > 10 && f[7] == 0;
            if f[4] != 64 && !eack {
                return Err("link retired".into());
            }
            // Cumulative ACKs may retire only bytes that have actually been written.
            let distance = self.written_seq.wrapping_sub(f[6]);
            if distance > 127 {
                return Err("ack ahead of write".into());
            }
            if distance <= self.outstanding {
                self.outstanding = distance;
                self.flights
                    .retain(|p| self.written_seq.wrapping_sub(p.wire[5]) < distance);
                if eack {
                    let seen = &f[9..n - 1];
                    let offsets: Vec<_> = seen.iter().map(|s| s.wrapping_sub(f[6])).collect();
                    if offsets.iter().any(|d| *d == 0 || *d > distance) {
                        return Err("sequence".into());
                    }
                    let last = *offsets.iter().max().ok_or("sequence")?;
                    self.flights.retain(|p| !seen.contains(&p.wire[5]));
                    for p in &mut self.flights {
                        if p.wire[5].wrapping_sub(f[6]) < last && !p.expedited {
                            p.expedited = true;
                            p.gap = true;
                        }
                    }
                }
            }
            if eack {
                continue;
            }
            if n == 9 {
                if f[7] != 0 {
                    return Err("ack channel".into());
                }
                continue;
            }
            if f[7] != self.channel {
                return Err("wrong channel".into());
            }
            let delta = f[5].wrapping_sub(self.ack);
            if delta == 0 || delta > 127 {
                self.packet(&[], 0)?;
                continue;
            }
            if self.expected.is_some() && delta > 32 {
                return Err("sequence".into());
            }
            if delta > 1 {
                if let Some(old) = self.gaps.iter().find(|v| v[5] == f[5]) {
                    if old[9..] != f[9..] {
                        return Err("sequence".into());
                    }
                } else {
                    if self.gaps.iter().map(Vec::len).sum::<usize>() + n > 262144 {
                        return Err("sequence".into());
                    }
                    self.gap_at.get_or_insert_with(Instant::now);
                    self.gaps.push(f);
                }
            } else {
                self.deliver(&f)?;
                while let Some(pos) = self
                    .gaps
                    .iter()
                    .position(|v| v[5] == self.ack.wrapping_add(1))
                {
                    let next = self.gaps.swap_remove(pos);
                    self.deliver(&next)?;
                }
            }
            if self.gaps.is_empty() {
                self.gap_at = None;
                self.queue.retain(|p| p.bytes[4] != 0x60);
                self.packet(&[], 0)?;
            } else if self.retry_limit > 0 {
                let mut seqs: Vec<_> = self.gaps.iter().map(|v| v[5]).collect();
                seqs.sort_by_key(|s| s.wrapping_sub(self.ack));
                seqs.truncate(self.max);
                let mut ack = vec![
                    255,
                    90,
                    0,
                    (seqs.len() + 10) as u8,
                    0x60,
                    self.written_seq,
                    self.ack,
                    0,
                ];
                ack.push(checksum(&ack));
                ack.extend(&seqs);
                ack.push(checksum(&seqs));
                if self.queue.front().is_some_and(|p| p.bytes[4] == 0x60) {
                    self.queue.pop_front();
                }
                if self.queue.len() >= 64 {
                    return Err("queue".into());
                }
                self.queue.push_front(Packet {
                    bytes: ack,
                    event: 0,
                });
            }
        }
        Ok(())
    }
    fn deliver(&mut self, f: &[u8]) -> R<()> {
        self.ack = f[5];
        self.control.extend(&f[9..f.len() - 1]);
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
        Ok(())
    }
}
