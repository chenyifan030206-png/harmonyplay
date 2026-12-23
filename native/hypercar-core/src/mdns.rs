//! Interface-scoped DNS-SD for an already identified accessory. No process-wide resolver.
use crate::runtime::{write, Lease, Result};
use std::{
    collections::HashMap,
    ffi::c_void,
    io::{ErrorKind, Read},
    net::*,
    os::fd::AsRawFd,
    time::{Duration, Instant},
};
const CTRL: &str = "_carplay-ctrl._tcp.local";
const AIR: &str = "_airplay._tcp.local";
extern "C" {
    fn hp_dns_read(p: *mut c_void, fd: i32, out: *mut u8, cap: usize, source: *mut u8) -> i32;
}
fn word(b: &[u8], i: usize) -> Option<u16> {
    Some(u16::from_be_bytes(b.get(i..i + 2)?.try_into().ok()?))
}
fn name(b: &[u8], i: &mut usize) -> Option<String> {
    let mut p = *i;
    let mut jumped = false;
    let mut labels = Vec::new();
    let mut size = 0;
    for _ in 0..64 {
        let n = *b.get(p)? as usize;
        if n & 192 == 192 {
            let target = (word(b, p)? & 16383) as usize;
            if target >= p {
                return None;
            }
            if !jumped {
                *i = p + 2;
                jumped = true
            }
            p = target;
            continue;
        }
        p += 1;
        if n == 0 {
            if !jumped {
                *i = p
            }
            return Some(labels.join("."));
        }
        size += n + 1;
        if n > 63 || size > 254 {
            return None;
        }
        let part = std::str::from_utf8(b.get(p..p + n)?).ok()?;
        if part.contains(['.', '\0']) {
            return None;
        }
        labels.push(part.to_ascii_lowercase());
        p += n
    }
    None
}
fn encode(s: &str) -> Vec<u8> {
    let mut b = vec![];
    for p in s.split('.') {
        b.push(p.len() as u8);
        b.extend(p.as_bytes())
    }
    b.push(0);
    b
}
fn question(s: &str, k: u16) -> Vec<u8> {
    let mut q = vec![0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0];
    q.extend(encode(s));
    q.extend(k.to_be_bytes());
    q.extend([0, 1]);
    q
}
fn record(b: &mut Vec<u8>, s: &str, k: u16, ttl: u32, v: Vec<u8>) {
    b.extend(encode(s));
    b.extend(k.to_be_bytes());
    b.extend([if k == 12 { 0 } else { 128 }, 1]);
    b.extend(ttl.to_be_bytes());
    b.extend((v.len() as u16).to_be_bytes());
    b.extend(v)
}
fn address(a: IpAddr) -> (u16, Vec<u8>) {
    match a {
        IpAddr::V4(v) => (1, v.octets().to_vec()),
        IpAddr::V6(v) => (28, v.octets().to_vec()),
    }
}
type Cache = HashMap<(String, u16), (Instant, String, u16)>;
fn identity(v: &str) -> bool {
    !v.is_empty()
        && v.len() <= 63
        && v.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b":.-".contains(&b))
}
fn parse(b: &[u8], source: IpAddr, cache: &mut Cache, instance: &str, host: &str) -> Option<bool> {
    let flags = word(b, 2)?;
    if flags & 0x780f != 0 {
        return None;
    }
    let mut p = 12;
    let mut respond = false;
    let q = word(b, 4)?;
    let count = word(b, 6)? as usize + word(b, 8)? as usize + word(b, 10)? as usize;
    if count + q as usize > 128 {
        return None;
    }
    for _ in 0..q {
        let s = name(b, &mut p)?;
        if word(b, p + 2)? & 0x7fff == 1 && (s == CTRL || s == instance || s == host) {
            respond = true
        }
        p += 4
    }
    if flags & 0x8000 == 0 {
        return Some(respond);
    }
    let mut changes = Vec::new();
    for _ in 0..count {
        let s = name(b, &mut p)?;
        let k = word(b, p)?;
        let class = word(b, p + 2)?;
        let ttl = u32::from_be_bytes(b.get(p + 4..p + 8)?.try_into().ok()?);
        let n = word(b, p + 8)? as usize;
        p += 10;
        let v = b.get(p..p + n)?;
        let mut i = p;
        p += n;
        if class & 0x7fff != 1 {
            continue;
        }
        let mut port = 0;
        let text = match k {
            12 if s == AIR => {
                let a = name(b, &mut i)?;
                if i != p || !a.ends_with("._airplay._tcp.local") {
                    continue;
                }
                a
            }
            33 => {
                if n < 7 {
                    return None;
                }
                port = word(v, 4)?;
                i += 6;
                let a = name(b, &mut i)?;
                if i != p || !a.ends_with(".local") {
                    continue;
                }
                a
            }
            16 => {
                let mut id = None;
                let mut j = 0;
                while j < v.len() {
                    let len = v[j] as usize;
                    j += 1;
                    let row = v.get(j..j + len)?;
                    j += len;
                    if row.len() >= 9 && row[..9].eq_ignore_ascii_case(b"deviceid=") {
                        if id.is_some() {
                            return None;
                        }
                        let value = std::str::from_utf8(&row[9..]).ok()?;
                        if !identity(value) {
                            return None;
                        }
                        id = Some(value.to_string())
                    }
                }
                id.unwrap_or_default()
            }
            1 | 28 => {
                let (ty, ip) = address(source);
                if ty != k || ip != v {
                    port = 1
                }
                String::new()
            }
            _ => continue,
        };
        let key = if k == 12 { (text.clone(), k) } else { (s, k) };
        changes.push((key, ttl, text, port))
    }
    for (key, ttl, text, port) in changes {
        if ttl == 0 {
            cache.remove(&key);
        } else if cache.len() < 128 || cache.contains_key(&key) {
            cache.insert(
                key,
                (
                    Instant::now() + Duration::from_secs(ttl.min(120) as u64),
                    text,
                    port,
                ),
            );
        }
    }
    Some(false)
}
fn invite(l: &Lease, mut s: TcpStream, peer: SocketAddr) -> Result<()> {
    if !l.candidate(peer, false) || s.local_addr().map_err(|_| -4)?.ip() != l.local {
        return Err(-4);
    }
    s.set_nonblocking(true).map_err(|_| -4)?;
    let mut b = [0; 16384];
    let mut used = 0;
    let until = Instant::now() + Duration::from_secs(2);
    while used < b.len() && Instant::now() < until && l.active() {
        match s.read(&mut b[used..]) {
            Ok(0) => break,
            Ok(n) => used += n,
            Err(e) if e.kind() == ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(3));
                continue;
            }
            Err(_) => break,
        }
        if !b[..used].ends_with(b"\r\n\r\n") {
            continue;
        }
        let mut lines = std::str::from_utf8(&b[..used - 4])
            .map_err(|_| -4)?
            .split("\r\n");
        let req: Vec<_> = lines.next().ok_or(-4)?.split(' ').collect();
        if req.len() != 3
            || req[0] != "GET"
            || req[1].split('?').next() != Some("/ctrl-int/1/connect")
            || !matches!(req[2], "HTTP/1.1" | "HTTP/1.0")
        {
            return Err(-4);
        }
        let mut seen = None;
        for line in lines {
            let (k, v) = line.split_once(':').ok_or(-4)?;
            if k.is_empty()
                || !k.bytes().all(|x| x.is_ascii_alphanumeric() || x == b'-')
                || v.contains(['\r', '\n', '\0'])
            {
                return Err(-4);
            }
            match k.to_ascii_lowercase().as_str() {
                "airplay-receiver-device-id" => {
                    if seen.is_some()
                        || !identity(v.trim())
                        || (!l.receiver().is_empty()
                            && !v.trim().eq_ignore_ascii_case(l.receiver()))
                    {
                        return Err(-4);
                    }
                    seen = Some(v.trim().to_string())
                }
                "transfer-encoding" => return Err(-4),
                "content-length" if v.trim() != "0" => return Err(-4),
                _ => (),
            }
        }
        let id = seen.ok_or(-4)?;
        if !l.candidate(peer, true) {
            return Err(-4);
        }
        if l.receiver().is_empty() {
            l.discovered.set(id).map_err(|_| -4)?
        }
        return write(
            l,
            &mut s,
            b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            500,
        );
    }
    Err(-4)
}
pub struct Service<'a> {
    l: &'a Lease,
    dns: UdpSocket,
    dst: SocketAddr,
    server: TcpListener,
    port: u16,
    sources: HashMap<IpAddr, Cache>,
    first_seen: Option<(IpAddr, String, u16, Instant)>,
    instance: String,
    host: String,
    next: Instant,
    invited: bool,
}
impl<'a> Service<'a> {
    pub fn new(l: &'a Lease) -> Result<Self> {
        let dns = l.udp(4, 0)?;
        let server = l.listen()?;
        let port = server.local_addr().map_err(|_| -4)?.port();
        let dst = if l.local.is_ipv6() {
            SocketAddr::V6(SocketAddrV6::new(
                "ff02::fb".parse().unwrap(),
                5353,
                0,
                l.index,
            ))
        } else {
            SocketAddr::from(([224, 0, 0, 251], 5353))
        };
        let stem = format!("harmonyplay-{:x}", port);
        let mut s = Self {
            l,
            dns,
            dst,
            server,
            port,
            sources: HashMap::new(),
            first_seen: None,
            instance: format!("{stem}.{CTRL}"),
            host: format!("{stem}.local"),
            next: Instant::now(),
            invited: false,
        };
        s.announce(120)?;
        l.emit(3);
        Ok(s)
    }
    fn send(&self, b: Vec<u8>) -> Result<()> {
        if self.dns.send_to(&b, self.dst).ok() == Some(b.len()) {
            Ok(())
        } else {
            Err(-4)
        }
    }
    fn announce(&mut self, ttl: u32) -> Result<()> {
        let mut b = vec![0, 0, 132, 0, 0, 0, 0, 4, 0, 0, 0, 0];
        record(&mut b, CTRL, 12, ttl, encode(&self.instance));
        let mut srv = vec![0; 4];
        srv.extend(self.port.to_be_bytes());
        srv.extend(encode(&self.host));
        record(&mut b, &self.instance, 33, ttl, srv);
        let mut txt = vec![];
        for v in [
            format!("id={}", self.l.h.sender_id),
            format!("srcvers={}", self.l.h.version),
        ] {
            txt.push(v.len() as u8);
            txt.extend(v.as_bytes())
        }
        record(&mut b, &self.instance, 16, ttl, txt);
        let (k, a) = address(self.l.local);
        record(&mut b, &self.host, k, ttl, a);
        self.next = Instant::now() + Duration::from_secs(50);
        self.send(b)
    }
    pub fn pump(&mut self) -> Result<()> {
        self.l.check()?;
        let mut b = [0; 9000];
        let mut reply = false;
        for _ in 0..8 {
            let mut origin = [0u8; 46];
            let n = unsafe {
                hp_dns_read(
                    self.l.raw,
                    self.dns.as_raw_fd(),
                    b.as_mut_ptr(),
                    b.len(),
                    origin.as_mut_ptr(),
                )
            };
            if n < 0 {
                return Err(-4);
            }
            if n == 0 {
                break;
            }
            let Some(src) = std::str::from_utf8(&origin)
                .ok()
                .and_then(|s| s.trim_end_matches(char::from(0)).parse::<IpAddr>().ok())
            else {
                continue;
            };
            if self.l.peer.get().is_some_and(|ip| ip != src) {
                continue;
            }
            if self.l.peer.get().is_none() && !self.l.h.receiver_id.is_empty() && b[2] & 128 != 0 {
                continue;
            }
            if !self.sources.contains_key(&src) && self.sources.len() >= 8 {
                continue;
            }
            reply |= parse(
                &b[..n as usize],
                src,
                self.sources.entry(src).or_default(),
                &self.instance,
                &self.host,
            )
            .unwrap_or(false)
        }
        if reply || Instant::now() >= self.next {
            self.announce(120)?
        }
        self.sources.retain(|_, cache| {
            cache.retain(|_, v| v.0 > Instant::now());
            !cache.is_empty()
        });
        match self.server.accept() {
            Ok((s, p)) => {
                if !self.invited
                    && self.l.h.endpoint.zip(self.l.h.peer).is_none()
                    && self.l.candidate(p, false)
                {
                    invite(self.l, s, p)?;
                    self.invited = true;
                    self.l.emit(5)
                }
            }
            Err(e) if e.kind() == ErrorKind::WouldBlock => (),
            Err(_) => return Err(-4),
        }
        Ok(())
    }

    fn resolve(&mut self, ask: bool) -> Result<Option<u16>> {
        self.pump()?;
        let legacy = self.l.h.receiver_id.is_empty();
        let evidence = self.l.h.evidence.lock().unwrap().clone();
        if legacy {
            if let Some(id) = evidence.id.as_deref() {
                if !identity(id) {
                    return Err(-4);
                }
                if self.l.receiver().is_empty() {
                    self.l.discovered.set(id.to_owned()).map_err(|_| -4)?;
                }
                if !self.l.receiver().eq_ignore_ascii_case(id) {
                    return Err(-4);
                }
                if let Some(src) = evidence.peer {
                    if src.is_ipv6() != self.l.local.is_ipv6() {
                        return Ok(None);
                    }
                    let peer = match src {
                        IpAddr::V4(ip) => SocketAddr::from((ip, 0)),
                        IpAddr::V6(ip) => SocketAddr::V6(SocketAddrV6::new(ip, 0, 0, self.l.index)),
                    };
                    if !self.l.candidate(peer, true) {
                        return Err(-4);
                    }
                }
                if self.l.peer.get().is_some() && evidence.port.is_some() {
                    return Ok(evidence.port);
                }
            }
        }
        if self.l.peer.get().is_some() {
            if let Some(port) = self.l.h.endpoint {
                return Ok(Some(port));
            }
        } else if !legacy {
            return Ok(None);
        }
        if ask {
            self.send(question(AIR, 12))?
        }
        let mut found = None;
        let mut budget = 12;
        for (&source, cache) in &self.sources {
            if self.l.peer.get().is_some_and(|ip| ip != source) {
                continue;
            }
            for ((instance, ty), _) in cache {
                if *ty != 12 {
                    continue;
                }
                if ask && budget >= 3 {
                    self.send(question(instance, 33))?;
                    self.send(question(instance, 16))?;
                    budget -= 3;
                }
                let Some((_, host, port)) = cache.get(&(instance.clone(), 33)) else {
                    continue;
                };
                let kind = address(source).0;
                if ask && budget > 0 {
                    self.send(question(host, kind))?;
                    budget -= 1;
                }
                let Some((_, id, _)) = cache.get(&(instance.clone(), 16)) else {
                    continue;
                };
                if !identity(id)
                    || *port == 0
                    || (!self.l.receiver().is_empty()
                        && !id.eq_ignore_ascii_case(self.l.receiver()))
                    || !cache.get(&(host.clone(), kind)).is_some_and(|a| a.2 == 0)
                {
                    continue;
                }
                let candidate = (source, id.clone(), *port);
                if found.as_ref().is_some_and(|old| old != &candidate) {
                    return Err(-4);
                }
                found = Some(candidate);
            }
        }
        if let Some((source, id, port)) = found {
            if !self.invited && self.l.peer.get().is_none() {
                // Leave a short interval for conflicting answers or a real invitation.
                if !self
                    .first_seen
                    .as_ref()
                    .is_some_and(|(ip, old, p, _)| *ip == source && old == &id && *p == port)
                {
                    self.first_seen = Some((source, id.clone(), port, Instant::now()));
                }
                if self
                    .first_seen
                    .as_ref()
                    .is_some_and(|(_, _, _, at)| at.elapsed() < Duration::from_millis(800))
                {
                    return Ok(None);
                }
                let peer = match source {
                    IpAddr::V4(ip) => SocketAddr::from((ip, port)),
                    IpAddr::V6(ip) => SocketAddr::V6(SocketAddrV6::new(ip, port, 0, self.l.index)),
                };
                if !legacy || !self.l.candidate(peer, true) {
                    return Err(-4);
                }
                if self.l.receiver().is_empty() {
                    self.l.discovered.set(id).map_err(|_| -4)?;
                }
                self.l.emit(20);
            }
            return Ok(Some(port));
        }
        self.first_seen = None;
        Ok(None)
    }
}
// The same netId, interface and generation may own a listener on each family.
// A 5703-only lease may resolve an unambiguous, source-matched DNS-SD endpoint.
pub fn connect(leases: &[Lease], mode: u32) -> Result<()> {
    let mut services: Vec<_> = leases.iter().filter_map(|l| Service::new(l).ok()).collect();
    if services.is_empty() {
        return Err(-4);
    }
    let start = Instant::now();
    let mut next = start;
    while start.elapsed() < Duration::from_secs(20) {
        let ask = Instant::now() >= next;
        if ask {
            next = Instant::now() + Duration::from_secs(1)
        }
        let mut selected: Option<(usize, u16)> = None;
        for i in 0..services.len() {
            if let Some(port) = services[i].resolve(ask)? {
                if let Some((old, _)) = selected {
                    if !services[old]
                        .l
                        .receiver()
                        .eq_ignore_ascii_case(services[i].l.receiver())
                    {
                        return Err(-4);
                    }
                } else {
                    selected = Some((i, port));
                }
            }
        }
        if let Some((i, port)) = selected {
            let mut chosen = services.swap_remove(i);
            drop(services);
            let l = chosen.l;
            l.emit(if l.local.is_ipv4() { 1 } else { 2 });
            l.h.evidence
                .lock()
                .unwrap()
                .merge(Some(l.receiver()), l.peer.get(), Some(port), None)
                .map_err(|_| -13)?;
            l.h.provider.bind_receiver(l.receiver()).map_err(|_| -13)?;
            l.emit(4);
            return crate::rtsp::run(l, port, mode, &mut chosen);
        }
        std::thread::sleep(Duration::from_millis(20))
    }
    Err(-4)
}
impl Drop for Service<'_> {
    fn drop(&mut self) {
        if self.l.valid_net() {
            let _ = self.announce(0);
        }
    }
}
