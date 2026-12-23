//! In-process accessory engine with bounded Bluetooth I/O.
use crate::{
    runtime::{self, Handoff},
    Link, MAX,
};
use std::{
    ffi::{c_char, CStr},
    sync::{
        mpsc::{sync_channel, Receiver, SyncSender, TryRecvError},
        Mutex,
    },
    thread,
    time::Duration,
};

pub struct Negotiation {
    pub generation: u32,
    pub target: String,
    pub profile: String,
    pub local: String,
    pub code: zeroize::Zeroizing<Vec<u8>>,
    pub dir: std::path::PathBuf,
    pub syn: Vec<u8>,
    pub syn_ack: Vec<u8>,
    pub ack: Vec<u8>,
    pub remainder: Vec<u8>,
}
enum Request {
    Read,
    Write(Vec<u8>),
    Complete(Box<Handoff>),
    Trace(u8),
    Failed(i32),
}
struct Exchange {
    g: u32,
    rx: Receiver<Request>,
    tx: SyncSender<Vec<u8>>,
    waiting: Option<bool>,
}
static EXCHANGE: Mutex<Option<Exchange>> = Mutex::new(None);
pub struct BluetoothIo {
    tx: SyncSender<Request>,
    rx: Receiver<Vec<u8>>,
}
impl BluetoothIo {
    fn request(&self, r: Request) -> Result<Vec<u8>, String> {
        self.tx.send(r).map_err(|_| "cancelled")?;
        self.rx
            .recv_timeout(Duration::from_secs(20))
            .map_err(|_| "accessory I/O timeout".into())
    }
    pub fn trace(&self, code: u8) -> Result<(), String> {
        self.tx
            .send(Request::Trace(code))
            .map_err(|_| "cancelled".into())
    }
    pub fn publish(&self, h: Handoff) -> Result<(), String> {
        self.tx
            .send(Request::Complete(Box::new(h)))
            .map_err(|_| "cancelled".into())
    }
    pub fn receive(&self) -> Result<Vec<u8>, String> {
        self.request(Request::Read)
    }
    pub fn send(&self, data: Vec<u8>) -> Result<(), String> {
        if data.is_empty() || data.len() > MAX {
            return Err("invalid accessory output".into());
        }
        self.request(Request::Write(data)).map(|_| ())
    }
}
pub(crate) fn cancel(g: u32) {
    let mut guard = EXCHANGE.lock().unwrap();
    if guard.as_ref().is_some_and(|e| e.g == g) {
        *guard = None
    }
}
#[no_mangle]
unsafe extern "C" fn hp_auth_start(
    g: u32,
    target: *const c_char,
    profile: *const c_char,
    local: *const c_char,
    code: *const c_char,
    dir: *const c_char,
) -> bool {
    let mut active = crate::ACTIVE.lock().unwrap();
    if !active
        .as_ref()
        .is_some_and(|l| l.generation == g && !l.ack.is_empty())
    {
        return false;
    }
    let Link {
        offer: Some(offer),
        pending,
        ack,
        ..
    } = active.take().unwrap()
    else {
        return false;
    };
    let mut exchange = EXCHANGE.lock().unwrap();
    if exchange.is_some() {
        return false;
    }
    let target = CStr::from_ptr(target).to_string_lossy().into_owned();
    let profile = CStr::from_ptr(profile).to_string_lossy().into_owned();
    let n = Negotiation {
        generation: g,
        target: target.clone(),
        profile: profile.clone(),
        local: CStr::from_ptr(local).to_string_lossy().into_owned(),
        code: zeroize::Zeroizing::new(CStr::from_ptr(code).to_bytes().to_vec()),
        dir: CStr::from_ptr(dir).to_string_lossy().into_owned().into(),
        syn: offer.bytes,
        syn_ack: offer.reply,
        ack,
        remainder: pending,
    };
    runtime::activate(g);
    let (to_ui, rx) = sync_channel(1);
    let (tx, to_worker) = sync_channel(1);
    if thread::Builder::new()
        .name("HP-accessory".into())
        .spawn(move || {
            let io = BluetoothIo {
                tx: to_ui,
                rx: to_worker,
            };
            let outcome = crate::engine::start(n, &io);
            if let Err(reason) = &outcome {
                runtime::revoke(g);
                let code = match reason.as_str() {
                    "retry limit" => -14,
                    "restart limit" => -15,
                    "peer reset" => -16,
                    "transport changed" => -17,
                    "link timeout" | "accessory I/O timeout" => -18,
                    "HUKS" => -2,
                    "certificate" => -3,
                    "challenge" => -4,
                    "pair code required" => -5,
                    "binding verification" | "key mismatch" => -6,
                    "unsupported network" => -7,
                    "identity" => -8,
                    "identification" | "message list" => -9,
                    "sequence" | "wrong channel" | "ack ahead of write" | "ack channel" => -10,
                    "receiver ID"
                    | "port"
                    | "receiver key"
                    | "unsupported session"
                    | "network changed"
                    | "endpoint conflict" => -11,
                    "unexpected proof or endpoint" | "proof parameter" => -12,
                    "header" | "checksum" | "CSM" => -13,
                    "binding read" | "binding size" => -6,
                    _ => -1,
                };
                let _ = io.tx.send(Request::Failed(code));
            }
        })
        .is_err()
    {
        return false;
    }
    *exchange = Some(Exchange {
        g,
        rx,
        tx,
        waiting: None,
    });
    true
}
/// No synchronous Bluetooth or certificate work on the UI thread. A write is
/// acknowledged only after all SPP chunks have completed.
#[no_mangle]
unsafe extern "C" fn hp_auth_step(
    g: u32,
    input: *const u8,
    n: usize,
    out: *mut u8,
    capacity: usize,
) -> i32 {
    if n > MAX || capacity < MAX + 1 || out.is_null() || n > 0 && input.is_null() {
        return -1;
    }
    let mut guard = EXCHANGE.lock().unwrap();
    let Some(e) = guard.as_mut().filter(|e| e.g == g) else {
        return -1;
    };
    if let Some(read) = e.waiting.take() {
        // An empty response to Read is a clock tick. Only a completed
        // write request may report write completion.
        if !read && n > 0 {
            return -1;
        }
        let response = if read && n > 0 {
            std::slice::from_raw_parts(input, n).to_vec()
        } else {
            vec![]
        };
        if e.tx.try_send(response).is_err() {
            return -1;
        }
    } else if n != 0 {
        return -1;
    }
    match e.rx.try_recv() {
        Err(TryRecvError::Empty) => *out = 0,
        Err(TryRecvError::Disconnected) => return -1,
        Ok(Request::Read) => {
            *out = 1;
            e.waiting = Some(true)
        }
        Ok(Request::Write(data)) => {
            *out = 2;
            e.waiting = Some(false);
            std::ptr::copy_nonoverlapping(data.as_ptr(), out.add(1), data.len());
            return (data.len() + 1) as i32;
        }
        Ok(Request::Failed(code)) => return code,
        Ok(Request::Trace(code)) => *out = code,
        Ok(Request::Complete(h)) => {
            if runtime::offer(*h).is_err() {
                return -1;
            }
            *out = 3
        }
    }
    1
}
