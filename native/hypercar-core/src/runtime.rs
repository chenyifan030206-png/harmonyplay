//! A verified Bluetooth handoff is consumed once. No endpoint, identity or success setter in N-API.
use crate::{mdns, session::AuthorizedProvider};
use std::{
    collections::VecDeque,
    ffi::{c_char, c_void, CStr, CString},
    net::{IpAddr, SocketAddr, TcpListener, TcpStream, UdpSocket},
    os::fd::FromRawFd,
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering},
        Arc, Mutex,
    },
    thread,
    time::{Duration, Instant},
};

pub type Result<T> = std::result::Result<T, i32>;
// Bluetooth can deliver 4301 after the 5703 lease has already started.
// All writers compare before filling missing fields; never replace a pin.
#[derive(Default, Clone)]
pub struct Evidence {
    pub id: Option<String>,
    pub peer: Option<IpAddr>,
    pub port: Option<u16>,
    pub key: Option<[u8; 32]>,
}
impl Evidence {
    pub fn merge(
        &mut self,
        id: Option<&str>,
        peer: Option<IpAddr>,
        port: Option<u16>,
        key: Option<[u8; 32]>,
    ) -> std::result::Result<(), String> {
        if self
            .id
            .as_deref()
            .zip(id)
            .is_some_and(|(a, b)| !a.eq_ignore_ascii_case(b))
            || self.peer.zip(peer).is_some_and(|(a, b)| a != b)
            || self.port.zip(port).is_some_and(|(a, b)| a != b)
            || self.key.zip(key).is_some_and(|(a, b)| a != b)
        {
            return Err("endpoint conflict".into());
        }
        if self.id.is_none() {
            self.id = id.map(str::to_owned)
        }
        self.peer = self.peer.or(peer);
        self.port = self.port.or(port);
        self.key = self.key.or(key);
        Ok(())
    }
}
pub struct Handoff {
    pub evidence: Arc<Mutex<Evidence>>,
    pub generation: u32,
    pub target: String,
    pub profile: String,
    pub ssid: String,
    pub psk: String,
    pub security: u8,
    pub peer: Option<IpAddr>,
    pub endpoint: Option<u16>,
    pub receiver_id: String,
    pub sender_id: String,
    pub version: String,
    pub provider: Box<dyn AuthorizedProvider + Send + Sync>,
}
struct Job {
    generation: u32,
    stop: AtomicBool,
    player: AtomicU32,
    playback: AtomicU32,
    authorized: AtomicBool,
    events: Mutex<VecDeque<(i32, Instant)>>,
}
static JOB: Mutex<Option<Arc<Job>>> = Mutex::new(None);
static NEXT: Mutex<Option<Handoff>> = Mutex::new(None);
static LIVE: AtomicU32 = AtomicU32::new(0);
pub(crate) fn live(g: u32) -> bool {
    LIVE.load(Ordering::Acquire) == g
}
pub(crate) fn revoke(g: u32) {
    let _ = LIVE.compare_exchange(g, 0, Ordering::AcqRel, Ordering::Acquire);
}
pub(crate) fn activate(g: u32) {
    LIVE.store(g, Ordering::Release)
}
static BUSY: AtomicBool = AtomicBool::new(false);

/// Called only by the in-process accessory verifier following a validated, current iAP2 exchange.
pub(crate) fn offer(h: Handoff) -> Result<()> {
    let safe = |s: &str| {
        !s.is_empty()
            && s.len() <= 63
            && s.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b":.-".contains(&b))
    };
    if h.generation == 0
        || !h.provider.current(h.generation)
        || !safe(&h.sender_id)
        || (if h.receiver_id.is_empty() {
            h.endpoint.is_some() || h.peer.is_some()
        } else {
            !safe(&h.receiver_id)
        })
        || !safe(&h.version)
        || h.ssid.is_empty()
        || h.ssid.len() > 32
        || h.psk.is_empty()
        || !matches!(h.security, 2..=4)
        || h.psk.len() > 63
        || h.ssid.contains('\0')
        || h.psk.contains('\0')
        || h.endpoint == Some(0)
    {
        return Err(-1);
    }
    let mut next = NEXT.lock().unwrap();
    if next.is_some() {
        return Err(-1);
    }
    *next = Some(h);
    Ok(())
}
#[no_mangle]
unsafe extern "C" fn hp_credentials(
    g: u32,
    target: *const c_char,
    profile: *const c_char,
    buf: *mut u8,
    cap: usize,
) -> bool {
    let mut pending = NEXT.lock().unwrap();
    let Some(h) = pending.as_mut() else {
        return false;
    };
    if h.generation != g
        || h.target.as_bytes() != CStr::from_ptr(target).to_bytes()
        || h.profile.as_bytes() != CStr::from_ptr(profile).to_bytes()
        || h.ssid.is_empty()
        || h.psk.is_empty()
        || cap < 98
        || !h.provider.current(g)
    {
        return false;
    }
    let out = std::slice::from_raw_parts_mut(buf, cap);
    out[..h.ssid.len()].copy_from_slice(h.ssid.as_bytes());
    out[33..33 + h.psk.len()].copy_from_slice(h.psk.as_bytes());
    out[97] = h.security;
    h.ssid = String::new();
    h.psk = String::new();
    true
}
#[no_mangle]
extern "C" fn hp_cancel(g: u32) {
    let _ = LIVE.compare_exchange(g, 0, Ordering::AcqRel, Ordering::Acquire);
    let mut next = NEXT.lock().unwrap();
    if next.as_ref().is_some_and(|h| h.generation == g) {
        *next = None
    }
    let mut job = JOB.lock().unwrap();
    if job.as_ref().is_some_and(|j| j.generation == g) {
        job.take().unwrap().stop.store(true, Ordering::Release)
    }
}
#[no_mangle]
extern "C" fn hp_poll(g: u32, player: u32) -> i32 {
    let guard = JOB.lock().unwrap();
    let Some(j) = guard.as_ref().filter(|j| j.generation == g) else {
        return -1;
    };
    j.player.store(player & 3, Ordering::Relaxed);
    j.playback.store((player >> 2) & 3, Ordering::Relaxed);
    let mut q = j.events.lock().unwrap();
    while let Some((code, at)) = q.pop_front() {
        if code >= 0 && !live(g) {
            continue;
        }
        if code < 100
            || code >= 1000
            || (j.authorized.load(Ordering::Acquire) && at.elapsed() <= Duration::from_millis(240))
        {
            return code;
        }
    }
    0
}
pub(crate) fn playback(g: u32) -> Option<u8> {
    let guard = JOB.lock().unwrap();
    let j = guard.as_ref()?;
    if j.generation != g
        || !live(g)
        || j.stop.load(Ordering::Acquire)
        || !j.authorized.load(Ordering::Acquire)
    {
        return None;
    }
    Some(j.playback.load(Ordering::Relaxed) as u8)
}
impl Job {
    fn emit(&self, n: i32) {
        let mut q = self.events.lock().unwrap();
        if n < 0 {
            q.retain(|v| v.0 < 100 || v.0 >= 1000)
        }
        if (n < 100 || n >= 1000) && q.len() >= 32 {
            if let Some(i) = q.iter().position(|v| (100..1000).contains(&v.0)) {
                q.remove(i);
            }
        }
        if q.len() < 32 || n < 0 {
            q.push_back((n, Instant::now()))
        }
    }
}
#[no_mangle]
unsafe extern "C" fn hp_run(g: u32, net: i32, iface: *const c_char, mode: u32) -> bool {
    let mut next = NEXT.lock().unwrap();
    if mode > 3
        || !next.as_ref().is_some_and(|h| {
            h.generation == g && h.ssid.is_empty() && h.psk.is_empty() && h.provider.current(g)
        })
        || BUSY.swap(true, Ordering::AcqRel)
    {
        return false;
    }
    let h = next.take().unwrap();
    let name = CStr::from_ptr(iface).to_owned();
    let j = Arc::new(Job {
        generation: g,
        stop: false.into(),
        player: 0.into(),
        playback: 3.into(),
        authorized: false.into(),
        events: Mutex::new(VecDeque::new()),
    });
    *JOB.lock().unwrap() = Some(j.clone());
    if thread::Builder::new()
        .name("HP-session".into())
        .stack_size(8 << 20)
        .spawn(move || {
            let h = Arc::new(h);
            let leases: Vec<_> = [128, 32]
                .into_iter()
                .filter(|bits| h.peer.is_none_or(|a| a.is_ipv6() == (*bits == 128)))
                .filter_map(|bits| Lease::new(bits, h.clone(), net, &name, j.clone()).ok())
                .collect();
            let r = if leases.is_empty() {
                Err(-2)
            } else {
                mdns::connect(&leases, mode)
            };
            j.emit(r.err().unwrap_or(-1));
            BUSY.store(false, Ordering::Release);
        })
        .is_err()
    {
        BUSY.store(false, Ordering::Release);
        *JOB.lock().unwrap() = None;
        return false;
    }
    true
}
extern "C" {
    fn hp_candidate(p: *mut c_void, addr: *const c_char, pin: bool) -> bool;
    fn hp_select(
        bits: i32,
        net: i32,
        name: *const c_char,
        peer: *const c_char,
        out: *mut c_char,
        cap: usize,
    ) -> u32;
    fn hp_lease(
        net: i32,
        name: *const c_char,
        local: *const c_char,
        peer: *const c_char,
    ) -> *mut c_void;
    fn hp_release(p: *mut c_void);
    fn hp_current(p: *mut c_void) -> bool;
    fn hp_open(p: *mut c_void, mode: i32, port: u16) -> i32;
}
pub(crate) struct Lease {
    pub raw: *mut c_void,
    pub local: IpAddr,
    pub index: u32,
    pub h: Arc<Handoff>,
    pub peer: std::cell::Cell<Option<IpAddr>>,
    pub discovered: std::cell::OnceCell<String>,
    job: Arc<Job>,
}
impl Drop for Lease {
    fn drop(&mut self) {
        unsafe { hp_release(self.raw) }
    }
}
impl Lease {
    pub fn receiver(&self) -> &str {
        self.discovered.get().unwrap_or(&self.h.receiver_id)
    }
    fn new(bits: i32, h: Arc<Handoff>, net: i32, name: &CString, job: Arc<Job>) -> Result<Self> {
        let peer = CString::new(h.peer.map(|a| a.to_string()).unwrap_or_default()).unwrap();
        let mut buf = [0; 64];
        unsafe {
            let index = hp_select(
                bits,
                net,
                name.as_ptr(),
                peer.as_ptr(),
                buf.as_mut_ptr(),
                64,
            );
            if index == 0 {
                return Err(-2);
            }
            let local = CStr::from_ptr(buf.as_ptr())
                .to_str()
                .map_err(|_| -2)?
                .parse()
                .map_err(|_| -2)?;
            let raw = hp_lease(net, name.as_ptr(), buf.as_ptr(), peer.as_ptr());
            if raw.is_null() {
                return Err(-2);
            }
            let l = Self {
                raw,
                local,
                index,
                peer: std::cell::Cell::new(h.peer),
                discovered: Default::default(),
                h,
                job,
            };
            l.check()?;
            Ok(l)
        }
    }
    pub fn emit(&self, n: i32) {
        self.job.emit(n)
    }
    pub fn allow_playback_status(&self) {
        self.job.authorized.store(true, Ordering::Release);
    }
    pub fn player(&self) -> u32 {
        self.job.player.load(Ordering::Relaxed)
    }
    pub fn valid_net(&self) -> bool {
        unsafe { hp_current(self.raw) }
    }
    pub fn active(&self) -> bool {
        !self.job.stop.load(Ordering::Acquire) && self.h.provider.current(self.h.generation)
    }
    pub fn check(&self) -> Result<()> {
        if self.active() && self.valid_net() {
            Ok(())
        } else {
            Err(-2)
        }
    }
    pub fn matches(&self, a: SocketAddr) -> bool {
        self.peer.get() == Some(a.ip())
            && match a {
                SocketAddr::V6(v) => v.scope_id() == self.index,
                _ => true,
            }
    }
    pub fn candidate(&self, a: SocketAddr, pin: bool) -> bool {
        if matches!(a,SocketAddr::V6(v) if v.scope_id()!=self.index) {
            return false;
        }
        let addr = CString::new(a.ip().to_string()).unwrap();
        if !self.active() || !unsafe { hp_candidate(self.raw, addr.as_ptr(), pin) } {
            return false;
        }
        if pin {
            self.peer.set(Some(a.ip()))
        }
        true
    }
    fn fd(&self, mode: i32, port: u16) -> Result<i32> {
        self.check()?;
        let fd = unsafe { hp_open(self.raw, mode, port) };
        if fd < 0 {
            Err(-3)
        } else {
            Ok(fd)
        }
    }
    pub fn udp(&self, mode: i32, port: u16) -> Result<UdpSocket> {
        Ok(unsafe { UdpSocket::from_raw_fd(self.fd(mode, port)?) })
    }
    pub fn listen(&self) -> Result<TcpListener> {
        Ok(unsafe { TcpListener::from_raw_fd(self.fd(2, 0)?) })
    }
    pub fn tcp(&self, port: u16) -> Result<TcpStream> {
        self.tcp_while(port, || Ok(()))
    }
    pub fn tcp_while(
        &self,
        port: u16,
        mut progress: impl FnMut() -> Result<()>,
    ) -> Result<TcpStream> {
        let s = unsafe { TcpStream::from_raw_fd(self.fd(0, port)?) };
        let until = Instant::now() + Duration::from_secs(4);
        while Instant::now() < until && self.active() {
            if s.take_error().map_err(|_| -3)?.is_some() {
                break;
            }
            if let Ok(a) = s.peer_addr() {
                if self.matches(a)
                    && a.port() == port
                    && s.local_addr().map_err(|_| -3)?.ip() == self.local
                {
                    self.check()?;
                    s.set_nodelay(true).map_err(|_| -3)?;
                    return Ok(s);
                }
                break;
            }
            progress()?;
            thread::sleep(Duration::from_millis(5));
        }
        Err(-3)
    }
}
pub(crate) fn write(l: &Lease, s: &mut TcpStream, mut bytes: &[u8], ms: u64) -> Result<()> {
    use std::io::{ErrorKind, Write};
    let end = Instant::now() + Duration::from_millis(ms);
    l.check()?;
    while !bytes.is_empty() && l.active() && Instant::now() < end {
        match s.write(bytes) {
            Ok(0) => return Err(-5),
            Ok(n) => bytes = &bytes[n..],
            Err(e) if e.kind() == ErrorKind::WouldBlock => thread::sleep(Duration::from_millis(2)),
            Err(_) => return Err(-5),
        }
    }
    if bytes.is_empty() {
        Ok(())
    } else {
        Err(-5)
    }
}
