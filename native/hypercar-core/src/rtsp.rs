//! One RTSP connection from pair-verify through teardown, independent encrypted event socket.
use crate::{
    audio_formats,
    bplist::{self, Value as V},
    hid::{display_id, Controls},
    mdns::Service,
    modes::Modes,
    runtime::{write, Lease, Result},
    session::{self, ControlTransport},
    streams::{self, Output},
    wire::{self, ControlCipher},
};
use rand_core::{OsRng, RngCore};
use std::{
    collections::HashSet,
    io::{ErrorKind, Read},
    net::{TcpStream, UdpSocket},
    thread,
    time::{Duration, Instant},
};
const PLIST: &str = "application/x-apple-binary-plist";
fn checksum_valid(bytes: &[u8]) -> bool {
    crate::checksum(bytes) == 0
}
/// A reply or a standalone transport packet must be self-contained. Never
/// resync on a marker inside malformed payload or borrow a subsequent suffix.
pub(crate) fn valid_link_payload(mut bytes: &[u8]) -> bool {
    const HEADER: usize = 9;
    if bytes.is_empty() || bytes.len() > u16::MAX as usize {
        return false;
    }
    while !bytes.is_empty() {
        if let Some(rest) = bytes.strip_prefix(crate::DETECT) {
            bytes = rest;
            continue;
        }
        if bytes.len() < HEADER || !bytes.starts_with(&[0xff, 0x5a]) {
            return false;
        }
        let length = usize::from(u16::from_be_bytes([bytes[2], bytes[3]]));
        if length < HEADER
            || length == HEADER + 1
            || length > bytes.len()
            || !checksum_valid(&bytes[..HEADER])
            || !checksum_valid(&bytes[HEADER..length])
        {
            return false;
        }
        bytes = &bytes[length..];
    }
    true
}

struct Message {
    line: String,
    seq: u32,
    session: Option<String>,
    body: Vec<u8>,
}
fn decode(b: &[u8]) -> Result<Option<(Message, usize)>> {
    let Some(end) = b.windows(4).position(|v| v == b"\r\n\r\n") else {
        return if b.len() > 16384 { Err(-5) } else { Ok(None) };
    };
    if end > 16384 {
        return Err(-5);
    }
    let mut head = std::str::from_utf8(&b[..end])
        .map_err(|_| -5)?
        .split("\r\n");
    let line = head.next().ok_or(-5)?.to_owned();
    let (mut seq, mut size, mut session) = (None, None, None);
    for row in head {
        let (k, v) = row.split_once(':').ok_or(-5)?;
        let v = v.trim();
        if !k.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
            || v.contains(['\r', '\n', '\0'])
        {
            return Err(-5);
        }
        match k.to_ascii_lowercase().as_str() {
            "cseq" if seq.is_none() => seq = Some(v.parse().map_err(|_| -5)?),
            "content-length" if size.is_none() => size = Some(v.parse::<usize>().map_err(|_| -5)?),
            "session" if session.is_none() => {
                let token = v.split(';').next().ok_or(-5)?;
                if token.is_empty()
                    || token.len() > 128
                    || !token.bytes().all(|b| b.is_ascii_graphic())
                {
                    return Err(-5);
                }
                session = Some(token.to_owned())
            }
            "transfer-encoding" | "cseq" | "content-length" | "session" => return Err(-5),
            _ => (),
        }
    }
    let n = size.unwrap_or(0);
    if n > 1048576 {
        return Err(-5);
    }
    let consumed = end + 4 + n;
    if b.len() < consumed {
        return Ok(None);
    }
    Ok(Some((
        Message {
            line,
            seq: seq.ok_or(-5)?,
            session,
            body: b[end + 4..consumed].to_vec(),
        },
        consumed,
    )))
}
fn valid(v: &V) -> bool {
    if let Some(rows) = v.as_dict() {
        let mut keys = HashSet::new();
        return rows
            .iter()
            .all(|(k, v)| k.as_str().is_some_and(|s| keys.insert(s)) && valid(v));
    }
    v.as_array().is_none_or(|vs| vs.iter().all(valid))
}
fn plist(b: &[u8]) -> Result<V> {
    if b.is_empty() {
        return Ok(V::dict(vec![]));
    }
    let v = bplist::parse_rtsp(b).map_err(|_| -6)?;
    if !valid(&v) || v.as_dict().is_none() || v.get("status").is_some_and(|s| s.as_int() != Some(0))
    {
        return Err(-6);
    }
    Ok(v)
}
struct Channel<'a> {
    l: &'a Lease,
    s: TcpStream,
    raw: Vec<u8>,
    plain: Vec<u8>,
    seq: u32,
    cipher: Option<ControlCipher>,
    session: Option<String>,
    pending: Option<(u32, Instant)>,
    event: bool,
    hid_requests: HashSet<u32>,
    retired_iap: HashSet<u32>,
    iap: std::collections::HashMap<u32, (Instant, u8)>,
}
impl<'a> Channel<'a> {
    fn new(l: &'a Lease, port: u16) -> Result<Self> {
        Ok(Self {
            l,
            s: l.tcp(port)?,
            raw: vec![],
            plain: vec![],
            seq: 0,
            cipher: None,
            session: None,
            pending: None,
            event: false,
            hid_requests: Default::default(),
            retired_iap: Default::default(),
            iap: Default::default(),
        })
    }
    fn read(&mut self) -> Result<Option<Message>> {
        if let Some((msg, n)) = decode(&self.plain)? {
            self.plain.drain(..n);
            return Ok(Some(msg));
        }
        let mut buf = [0u8; 16384];
        let n = match self.s.read(&mut buf) {
            Ok(0) => return Err(-5),
            Ok(n) => n,
            Err(e) if e.kind() == ErrorKind::WouldBlock => return Ok(None),
            Err(_) => return Err(-5),
        };
        if let Some(c) = &mut self.cipher {
            self.raw.extend(&buf[..n]);
            let (bytes, used) = c.decrypt(&self.raw).map_err(|_| -5)?;
            self.raw.drain(..used);
            self.plain.extend(bytes)
        } else {
            self.plain.extend(&buf[..n])
        }
        if self.plain.len() > 1100000 {
            return Err(-5);
        }
        if let Some((msg, n)) = decode(&self.plain)? {
            self.plain.drain(..n);
            return Ok(Some(msg));
        }
        Ok(None)
    }
    fn send(&mut self, head: String, body: &[u8]) -> Result<()> {
        let mut b = head.into_bytes();
        b.extend(body);
        if let Some(c) = &mut self.cipher {
            let (enc, count) = c.preview_encrypt(&b);
            write(self.l, &mut self.s, &enc, 750)?;
            c.commit_encrypt(count);
            Ok(())
        } else {
            write(self.l, &mut self.s, &b, 750)
        }
    }
    fn request(&mut self, method: &str, path: &str, body: &[u8], mime: &str) -> Result<()> {
        if self.pending.is_some() {
            return Err(-5);
        }
        self.seq = self.seq.checked_add(1).ok_or(-5)?;
        let mut extra = match path {
            "/pair-verify" | "/pair-setup" => "X-Apple-HKP: 2\r\nX-Apple-PD: 1\r\n",
            "/info" => "X-Apple-ProtocolVersion: 1\r\n",
            _ => "",
        }
        .to_string();
        if let Some(id) = &self.session {
            extra.push_str(&format!("Session: {id}\r\n"))
        }
        self.send(format!("{method} {path} RTSP/1.0\r\nCSeq: {}\r\nUser-Agent: HarmonyPlay/0.3.4\r\n{extra}Content-Type: {mime}\r\nContent-Length: {}\r\n\r\n",self.seq,body.len()),body)?;
        self.pending = Some((self.seq, Instant::now()));
        Ok(())
    }
    // Cancellation blocks application writes. Only a final encrypted TEARDOWN
    // may leave the old, still-valid lease before this descriptor closes.
    fn teardown(&mut self, uri: &str) {
        use std::io::Write;
        let Some(seq) = self.seq.checked_add(1) else {
            return;
        };
        let Some(cipher) = &self.cipher else { return };
        let session = self
            .session
            .as_ref()
            .map(|s| format!("Session: {s}\r\n"))
            .unwrap_or_default();
        let msg =
            format!("TEARDOWN {uri} RTSP/1.0\r\nCSeq: {seq}\r\n{session}Content-Length: 0\r\n\r\n");
        let (bytes, _) = cipher.preview_encrypt(msg.as_bytes());
        let mut tail = &bytes[..];
        let start = Instant::now();
        while !tail.is_empty() && start.elapsed() < Duration::from_millis(150) {
            match self.s.write(tail) {
                Ok(0) => break,
                Ok(n) => tail = &tail[n..],
                Err(e) if e.kind() == ErrorKind::WouldBlock => {
                    thread::sleep(Duration::from_millis(2))
                }
                Err(_) => break,
            }
        }
    }
    // Event input mode is fire-and-forget. Only a matching event
    // response may consume its CSeq. It never completes a control call.
    fn hid_mode(&mut self, id: V) -> Result<()> {
        if !self.event || self.cipher.is_none() {
            return Err(-5);
        }
        let body = bplist::encode(&V::dict(vec![
            ("type", V::str("hidSetInputMode")),
            (
                "params",
                V::dict(vec![("hidInputMode", V::int(0)), ("uuid", id)]),
            ),
        ]));
        self.request("POST", "/command", &body, PLIST)?;
        self.hid_requests.insert(self.seq);
        self.pending = None;
        Ok(())
    }
    fn flush_iap(&mut self) -> Result<()> {
        // A restarted proof has a new write window. At most four restarts,
        // each with at most eight outstanding requests. Never re-use CSeq.
        let epoch = self.l.h.provider.wifi_epoch();
        self.iap.retain(|seq, (_, sent_epoch)| {
            if *sent_epoch == epoch {
                true
            } else {
                self.retired_iap.insert(*seq);
                false
            }
        });
        if self
            .iap
            .values()
            .any(|(t, _)| t.elapsed() > Duration::from_secs(5))
        {
            return Err(-12);
        }
        if self.iap.len() >= 8 {
            return Ok(());
        }
        let g = self.l.h.generation;
        let provider = &self.l.h.provider;
        while let Some(event) = provider.take_wifi_event() {
            self.l.emit(30 + event as i32)
        }
        let Some(data) = provider.wifi_tx(g).map_err(|_| -12)? else {
            return Ok(());
        };
        if !valid_link_payload(&data) {
            return Err(-12);
        }
        let body = bplist::encode(&V::dict(vec![
            ("type", V::str("iAPSendMessage")),
            ("params", V::dict(vec![("data", V::Data(data.clone()))])),
        ]));
        // iAP ACKs may be needed to unblock a pending SETUP response.
        let pending = self.pending.take();
        self.request("POST", "/command", &body, PLIST)?;
        self.iap
            .insert(self.seq, (Instant::now(), provider.wifi_epoch()));
        self.pending = pending;
        provider.wifi_written(g, &data).map_err(|_| -12)
    }
    fn poll(&mut self, state: Option<&mut State>) -> Result<Option<Vec<u8>>> {
        if self
            .pending
            .is_some_and(|(_, t)| t.elapsed() > Duration::from_secs(8))
        {
            return Err(-5);
        }
        let Some(m) = self.read()? else {
            return Ok(None);
        };
        if m.line.starts_with("RTSP/1.0 ") {
            if self.retired_iap.remove(&m.seq)
                || self
                    .iap
                    .get(&m.seq)
                    .is_some_and(|(_, epoch)| *epoch != self.l.h.provider.wifi_epoch())
            {
                self.iap.remove(&m.seq);
                self.l.emit(32);
                return Ok(None);
            }
            if let Some(status) = m
                .line
                .split_whitespace()
                .nth(1)
                .and_then(|v| v.parse::<i32>().ok())
                .filter(|n| (300..=599).contains(n))
            {
                self.l.emit(1000 + status);
            }
            if self.event && self.hid_requests.remove(&m.seq) {
                if m.line.split_whitespace().nth(1) != Some("200") || plist(&m.body).is_err() {
                    self.l.emit(29);
                }
                return Ok(None);
            }
            if let Some((_, epoch)) = self.iap.remove(&m.seq) {
                if m.line.split_whitespace().nth(1) != Some("200") {
                    return Err(-12);
                }
                if m.session
                    .as_ref()
                    .is_some_and(|id| Some(id) != self.session.as_ref())
                {
                    return Err(-12);
                }
                if m.body.first() == Some(&0xff) {
                    let provider = &self.l.h.provider;
                    provider
                        .wifi_rx(self.l.h.generation, false, Some(epoch), &m.body)
                        .map_err(|_| -12)?;
                    self.l.emit(31);
                } else {
                    plist(&m.body).map_err(|_| -12)?;
                }
                return Ok(None);
            }
            if self.pending.take().map(|v| v.0) != Some(m.seq)
                || m.line.split_whitespace().nth(1) != Some("200")
            {
                return Err(-5);
            }
            if let Some(id) = m.session {
                if self.session.as_ref().is_some_and(|s| s != &id) {
                    return Err(-5);
                }
                self.session = Some(id)
            }
            return Ok(Some(m.body));
        }
        let ok = if let Some(st) = state {
            match m.line.as_str() {
                "OPTIONS * RTSP/1.0" => true,
                "POST /command RTSP/1.0" => st.command(self.l, &plist(&m.body)?, self.event)?,
                "TEARDOWN / RTSP/1.0" => {
                    st.end = true;
                    true
                }
                _ => false,
            }
        } else {
            false
        };
        let status = if ok { "200 OK" } else { "501 Not Implemented" };
        self.send(
            format!(
                "RTSP/1.0 {status}\r\nCSeq: {}\r\nContent-Length: 0\r\n\r\n",
                m.seq
            ),
            &[],
        )?;
        Ok(None)
    }
}
impl ControlTransport for Channel<'_> {
    fn secure(&mut self, r: [u8; 32], w: [u8; 32]) -> std::result::Result<(), String> {
        if self.cipher.is_some() || !self.plain.is_empty() || self.pending.is_some() {
            return Err("unexpected control boundary".into());
        }
        self.cipher = Some(ControlCipher::new(r, w));
        Ok(())
    }
    fn exchange(&mut self, path: &str, b: &[u8]) -> std::result::Result<Vec<u8>, String> {
        let mime = match path {
            "/pair-verify" | "/pair-setup" => "application/pairing+tlv8",
            "/auth-setup" => "application/octet-stream",
            _ => return Err("endpoint".into()),
        };
        if path == "/pair-setup" {
            self.l.emit(17)
        } else if path == "/auth-setup" {
            self.l.emit(14)
        } else {
            self.l.emit(13)
        }
        self.request("POST", path, b, mime)
            .map_err(|_| "auth write")?;
        while self.l.active() {
            if let Some(body) = self.poll(None).map_err(|_| "auth reply")? {
                return Ok(body);
            }
            thread::sleep(Duration::from_millis(3))
        }
        Err("cancelled".into())
    }
}
struct State {
    modes: Option<Modes>,
    controls: Option<Controls>,
    ready: bool,
    end: bool,
    idr: bool,
    dirty: bool,
    display: String,
}
impl State {
    fn command(&mut self, l: &Lease, v: &V, event: bool) -> Result<bool> {
        l.check()?;
        if v.get("type").and_then(V::as_str) == Some("iAPSendMessage") {
            let bytes = v
                .get("params")
                .and_then(|p| p.get("data"))
                .and_then(V::as_bytes)
                .filter(|b| b.len() <= 65535)
                .ok_or(-12)?;
            if bytes.is_empty() {
                return Ok(true);
            }
            l.h.provider
                .wifi_rx(l.h.generation, event, None, bytes)
                .map_err(|_| -12)?;
            return Ok(true);
        }
        let Some(m) = &mut self.modes else {
            return Ok(false);
        };
        let p = v.get("params").unwrap_or(v);
        if v.get("displayUUID")
            .is_some_and(|id| display_id(id).as_deref() != Some(self.display.as_str()))
        {
            return Ok(false);
        }
        if p.get("displayUUID")
            .is_some_and(|id| display_id(id).as_deref() != Some(self.display.as_str()))
        {
            return Ok(false);
        }
        match v.get("type").and_then(V::as_str) {
            Some("changeModes") => {
                if !m.change(p) {
                    self.end = true;
                    return Ok(false);
                }
                self.dirty = true;
                if !m.owned() {
                    self.end = true
                }
                Ok(true)
            }
            Some("modesChanged") => {
                let rows = p.get("resources").and_then(V::as_array).ok_or(-7)?;
                for r in rows {
                    if !m.matches_owner(
                        r.get("resourceID").and_then(V::as_int).ok_or(-7)?,
                        r.get("entity").and_then(V::as_int),
                    ) {
                        self.end = true
                    }
                }
                Ok(true)
            }
            Some("forceKeyFrame" | "requestUI") if m.owned() => {
                self.idr = true;
                Ok(true)
            }
            Some("hidSendReport")
                if self.ready
                    && m.owned()
                    && !self.end
                    && l.h.provider.media_authorized(l.h.generation) =>
            {
                let Some(code) = self.controls.as_mut().and_then(|c| c.process(v)) else {
                    return Ok(false);
                };
                if code != 0 {
                    l.emit(code)
                }
                Ok(true)
            }
            _ => Ok(false),
        }
    }
}
struct Session<'a> {
    control: Channel<'a>,
    event: Option<Channel<'a>>,
    timing: UdpSocket,
    state: State,
    uri: String,
}
impl Session<'_> {
    fn poll(&mut self) -> Result<Option<Vec<u8>>> {
        let l = self.control.l;
        if !l.active() {
            return Err(-2);
        }
        streams::timing(l, &self.timing)?;
        if self.event.is_some() {
            self.control.flush_iap()?;
        }
        if let Some(e) = &mut self.event {
            e.poll(Some(&mut self.state))?;
        }
        let result = self.control.poll(Some(&mut self.state))?;
        if self.state.end {
            return Err(-7);
        }
        Ok(result)
    }
    fn call(&mut self, method: &str, path: &str, body: Option<V>) -> Result<V> {
        let target = if path == "/" { &self.uri } else { path };
        let b = body.as_ref().map(bplist::encode).unwrap_or_default();
        self.control.request(method, target, &b, PLIST)?;
        loop {
            if let Some(b) = self.poll()? {
                return plist(&b);
            }
            thread::sleep(Duration::from_millis(2))
        }
    }
    fn setup(&mut self, fields: Vec<(&str, V)>, kind: i64, id: i64) -> Result<V> {
        let result = self.call(
            "SETUP",
            "/",
            Some(V::dict(vec![("streams", V::array(vec![V::dict(fields)]))])),
        )?;
        let rows = result.get("streams").and_then(V::as_array).ok_or(-6)?;
        if rows.len() != 1 {
            return Err(-6);
        }
        let row = &rows[0];
        if row.get("type").and_then(V::as_int) != Some(kind)
            || row
                .get("streamConnectionID")
                .is_some_and(|n| n.as_int() != Some(id))
            || row.get("status").is_some_and(|n| n.as_int() != Some(0))
        {
            return Err(-6);
        }
        Ok(row.clone())
    }
    fn project(&mut self, secret: &[u8; 32], mode: u32, dns: &mut Service) -> Result<()> {
        let l = self.control.l;
        let info = self.call("GET", "/info", None)?;
        if info.get("deviceID").is_some_and(|v| {
            !v.as_str()
                .is_some_and(|id| id.eq_ignore_ascii_case(l.receiver()))
        }) {
            return Err(-8);
        }
        let id9 = l.h.profile == "IDC23";
        l.emit(22);
        let (uuid, w, h, fps) = display(&info, id9)?;
        l.emit(23);
        let audio = mode & 2 != 0;
        if audio
            && !audio_formats::rows(&info, 100, "media").any(|(_, row)| {
                row.get("audioOutputFormats")
                    .and_then(V::as_int)
                    .is_some_and(|v| v > 0 && v & (1 << 15) != 0)
            })
        {
            return Err(-10);
        }
        let mut modes = Modes::initial(info.get("modes").ok_or(-7)?, audio).ok_or(-7)?;
        self.state.display = uuid.to_ascii_lowercase();
        if mode & 1 == 0 {
            self.state.controls = Some(Controls::new(&info, &uuid, (w, h)))
        }
        if id9 {
            // Advertise the receiver's initial ownership before the user take.
            // A rejection or intervening loss must stop the claim.
            modes.claim_audio().ok_or(-7)?;
            let initial = modes.declaration();
            self.state.modes = Some(modes);
            self.call("POST", "/command", Some(initial))?;
            l.emit(24);
            if self.state.dirty {
                return Err(-7);
            }
        } else {
            modes.claim().ok_or(-7)?;
            self.state.modes = Some(modes);
            self.call("RECORD", "/", None)?;
            l.emit(7);
        }
        let modes = self.state.modes.as_mut().ok_or(-7)?;
        if id9 {
            modes.claim().ok_or(-7)?;
        }
        let claim = modes.declaration();
        self.call("POST", "/command", Some(claim))?;
        l.emit(25);
        if id9 {
            if let Some(controls) = &self.state.controls {
                let event = self.event.as_mut().ok_or(-5)?;
                for id in &controls.bootstrap {
                    event.hid_mode(id.clone())?;
                }
                if !controls.bootstrap.is_empty() {
                    l.emit(26);
                }
            }
        }
        let vid = random_id()?;
        let video = self.setup(
            vec![
                ("type", V::int(110)),
                ("streamConnectionID", V::int(vid)),
                ("uuid", V::str(&uuid)),
                ("latencyMs", V::int(if id9 { 75 } else { 100 })),
            ],
            110,
            vid,
        )?;
        if video
            .get("uuid")
            .is_some_and(|u| display_id(u).as_deref() != Some(self.state.display.as_str()))
        {
            return Err(-6);
        }
        l.h.provider.screen_setup().map_err(|_| -12)?;
        let socket = l.tcp_while(port(&video, "dataPort")?, || {
            self.poll()?;
            Ok(())
        })?;
        l.emit(27);
        if id9 {
            self.call("RECORD", "/", None)?;
            l.emit(7);
        }
        let sound = if audio {
            let aid = random_id()?;
            if aid == vid {
                return Err(-6);
            }
            let row = self.setup(
                vec![
                    ("type", V::int(100)),
                    ("streamConnectionID", V::int(aid)),
                    ("audioFormat", V::int(1 << 15)),
                    ("audioType", V::str("media")),
                    ("audioLatencyMs", V::int(100)),
                    ("input", V::bool(false)),
                    ("supportsRTPPacketRedundancy", V::bool(false)),
                    ("spf", V::int(352)),
                ],
                100,
                aid,
            )?;
            for (k, v) in [
                ("audioFormat", 1 << 15),
                ("spf", 352),
                ("sr", 48000),
                ("ct", 1),
            ] {
                if row.get(k).is_some_and(|n| n.as_int() != Some(v)) {
                    return Err(-10);
                }
            }
            if row.get("input").is_some_and(|v| v.as_bool() != Some(false))
                || row
                    .get("audioType")
                    .is_some_and(|v| v.as_str() != Some("media"))
            {
                return Err(-10);
            }
            Some(streams::Audio::new(
                l.udp(1, port(&row, "dataPort")?)?,
                l.udp(1, port(&row, "controlPort")?)?,
                wire::stream_key(secret, aid as u64),
            ))
        } else {
            None
        };
        if audio {
            l.emit(28);
        }
        l.check()?;
        let wait = Instant::now();
        l.emit(18);
        loop {
            self.poll()?;
            if self.control.iap.is_empty() {
                l.h.provider.persist_verified().map_err(|_| -12)?;
                if l.h.provider.media_authorized(l.h.generation) {
                    break;
                }
            }
            if wait.elapsed() > Duration::from_secs(20) {
                return Err(-12);
            }
            thread::sleep(Duration::from_millis(3))
        }
        l.check()?;
        l.allow_playback_status();
        l.emit(19);
        l.emit(6);
        l.emit(8);
        let mut output = Output::new(
            l,
            socket,
            wire::stream_key(secret, vid as u64),
            sound,
            mode,
            (w, h, fps),
        )?;
        let mut last = Instant::now();
        let mut net = last;
        let mut feedback_after_media = false;
        let mut ready = false;
        let mut streaming = false;
        loop {
            if let Some(body) = self.poll()? {
                plist(&body)?;
                if feedback_after_media
                    && !streaming
                    && output.sent_media()
                    && l.h.provider.media_authorized(l.h.generation)
                {
                    streaming = true;
                    l.emit(16);
                }
                feedback_after_media = false;
            }
            if net.elapsed() >= Duration::from_millis(100) {
                dns.pump()?;
                net = Instant::now()
            }
            if self.control.pending.is_none() {
                if self.state.dirty {
                    self.state.dirty = false;
                    let b = bplist::encode(&self.state.modes.as_ref().unwrap().declaration());
                    self.control.request("POST", "/command", &b, PLIST)?
                } else if last.elapsed() >= Duration::from_secs(1) {
                    feedback_after_media = ready;
                    self.control.request("POST", "/feedback", &[], PLIST)?;
                    last = Instant::now()
                }
            }
            let video_ready = output.pump(
                l,
                self.state.controls.as_ref().map_or(0, |c| c.focus),
                std::mem::take(&mut self.state.idr),
            )?;
            self.state.ready = video_ready && output.sent_media();
            if !ready && self.state.ready {
                ready = true;
                l.emit(15)
            }
            thread::sleep(Duration::from_millis(3))
        }
    }
}
fn port(v: &V, k: &str) -> Result<u16> {
    v.get(k)
        .and_then(V::as_int)
        .filter(|n| (1..=65535).contains(n))
        .map(|n| n as u16)
        .ok_or(-6)
}
fn display(info: &V, id9: bool) -> Result<(String, u32, u32, u32)> {
    let displays = info.get("displays").and_then(V::as_array).ok_or(-6)?;
    for kind in [Some(110), Some(0), None] {
        let mut rows = displays.iter().filter(|v| match kind {
            Some(n) => v.get("type").and_then(V::as_int) == Some(n),
            None => id9 && v.get("type").is_none() && displays.len() == 1,
        });
        let Some(row) = rows.next() else { continue };
        if rows.next().is_some() {
            return Err(-6);
        }
        let mut uuid = None;
        for k in ["uuid", "UUID", "displayUUID"] {
            if let Some(v) = row.get(k) {
                let id = display_id(v).ok_or(-6)?;
                if uuid
                    .as_ref()
                    .is_some_and(|old: &String| !old.eq_ignore_ascii_case(&id))
                {
                    return Err(-6);
                }
                if uuid.is_none() {
                    uuid = Some(v.as_str().map(str::to_owned).unwrap_or(id));
                }
            }
        }
        let dim = |keys: [&str; 3]| {
            keys.into_iter()
                .take(if id9 { 3 } else { 1 })
                .find_map(|k| row.get(k))
                .and_then(V::as_int)
                .filter(|n| (64..=16384).contains(n))
                .ok_or(-6)
        };
        let (w, h) = (
            dim(["widthPixels", "pixelWidth", "width"])?,
            dim(["heightPixels", "pixelHeight", "height"])?,
        );
        let scale = 1f64.min(1280. / w as f64).min(720. / h as f64);
        let fps = row
            .get("maxFPS")
            .map_or(Some(30), V::as_int)
            .filter(|n| *n > 0)
            .ok_or(-6)?
            .min(30);
        return Ok((
            uuid.ok_or(-6)?,
            (w as f64 * scale) as u32 & !1,
            (h as f64 * scale) as u32 & !1,
            fps as u32,
        ));
    }
    Err(-6)
}
fn random_id() -> Result<i64> {
    let mut b = [0; 8];
    OsRng.try_fill_bytes(&mut b).map_err(|_| -6)?;
    Ok((i64::from_be_bytes(b) & i64::MAX).max(1))
}
pub fn run(l: &Lease, endpoint: u16, mode: u32, dns: &mut Service) -> Result<()> {
    let mut control = Channel::new(l, endpoint)?;
    let keys =
        session::verify_session(l.h.generation, l.h.provider.as_ref(), &mut control, &|_| {})
            .map_err(|e| match e.as_str() {
                "key mismatch" => -13,
                "HUKS" => -14,
                "MFi-SAP rejected or unavailable" => -15,
                _ if e.contains("pair-setup") => -16,
                _ if e.contains("pair-verify") || e.contains("receiver identity") => -17,
                _ => -8,
            })?;
    l.check()?;
    l.emit(12);
    let timing = l.udp(3, 0)?;
    let timing_port = timing.local_addr().map_err(|_| -3)?.port();
    let mut uuid = [0u8; 16];
    OsRng.try_fill_bytes(&mut uuid).map_err(|_| -6)?;
    uuid[6] = uuid[6] & 15 | 64;
    uuid[8] = uuid[8] & 63 | 128;
    let hex = format!("{:032X}", u128::from_be_bytes(uuid));
    let id = format!(
        "{}-{}-{}-{}-{}",
        &hex[..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..]
    );
    let host = match l.peer.get().ok_or(-2)? {
        std::net::IpAddr::V4(a) => a.to_string(),
        std::net::IpAddr::V6(a) => format!("[{a}%25{}]", l.index),
    };
    let mut s = Session {
        control,
        event: None,
        timing,
        uri: format!("rtsp://{host}/{}", random_id()?),
        state: State {
            modes: None,
            controls: None,
            ready: false,
            end: false,
            idr: false,
            dirty: false,
            display: String::new(),
        },
    };
    let setup = s.call(
        "SETUP",
        "/",
        Some(V::dict(vec![
            ("deviceID", V::str(&l.h.sender_id)),
            ("macAddress", V::str(&l.h.sender_id)),
            (
                "features",
                V::array(vec![V::str("iAPChannel"), V::str("videoPlayback")]),
            ),
            ("statsCollectionEnabled", V::bool(false)),
            ("updateSessionRequest", V::bool(false)),
            ("name", V::str("HarmonyPlay")),
            ("osName", V::str("HarmonyOS")),
            ("sourceVersion", V::str(&l.h.version)),
            ("sessionUUID", V::str(&id)),
            ("timingPort", V::int(timing_port.into())),
        ])),
    )?;
    let result = (|| {
        let mut event = Channel::new(l, port(&setup, "eventPort")?)?;
        let (r, w) = wire::derive_event_keys(&keys.shared_secret);
        event.secure(r, w).map_err(|_| -5)?;
        event.event = true;
        s.event = Some(event);
        l.emit(21);
        s.project(&keys.shared_secret, mode, dns)
    })();
    if l.valid_net() && l.h.provider.current(l.h.generation) && result != Err(-5) {
        s.control.teardown(&s.uri);
    }
    result
}
