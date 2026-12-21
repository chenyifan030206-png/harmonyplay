//! Transport for the in-process, authorized iAP2 implementation. Nothing registers
//! an engine in the unsigned build. Never expose registration through N-API.
use crate::{
    runtime::{self, Handoff},
    Link, MAX,
};
use std::{
    ffi::{c_char, CStr},
    sync::{
        mpsc::{sync_channel, Receiver, SyncSender, TryRecvError},
        Mutex, OnceLock,
    },
    thread,
    time::Duration,
};

pub struct Negotiation {
    pub generation: u32,
    pub target: String,
    pub profile: String,
    pub syn: Vec<u8>,
    pub syn_ack: Vec<u8>,
    pub ack: Vec<u8>,
    pub remainder: Vec<u8>,
}
pub type Engine = fn(Negotiation, &BluetoothIo) -> Result<Handoff, String>;
static ENGINE: OnceLock<Engine> = OnceLock::new();
pub fn register(engine: Engine) -> Result<(), Engine> {
    ENGINE.set(engine)
}

enum Request {
    Read,
    Write(Vec<u8>),
    Complete(Box<Handoff>),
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
unsafe extern "C" fn hp_auth_start(g: u32, target: *const c_char, profile: *const c_char) -> bool {
    let Some(engine) = ENGINE.get().copied() else {
        return false;
    };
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
        syn: offer.bytes,
        syn_ack: offer.reply,
        ack,
        remainder: pending,
    };
    let (to_ui, rx) = sync_channel(1);
    let (tx, to_worker) = sync_channel(1);
    if thread::Builder::new()
        .name("HP-accessory".into())
        .spawn(move || {
            let io = BluetoothIo {
                tx: to_ui,
                rx: to_worker,
            };
            if let Ok(h) = engine(n, &io) {
                if h.generation == g
                    && h.target == target
                    && h.profile == profile
                    && h.provider.current(g)
                {
                    let _ = io.tx.send(Request::Complete(Box::new(h)));
                }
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
        if read != (n > 0) {
            return -1;
        }
        let response = if read {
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
        Ok(Request::Complete(h)) => {
            *guard = None;
            if runtime::offer(*h).is_err() {
                return -1;
            }
            *out = 3
        }
    }
    1
}
