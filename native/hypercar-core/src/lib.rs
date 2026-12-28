//! GPL-3.0. Passive RFCOMM subset ported from HyperCar .699 Iap2LinkEngine.kt.
//! Authorized Wi-Fi sessions are isolated in runtime and never started from link ACK alone.
use std::sync::Mutex;
pub mod accessory;
mod certificate;
pub mod crypto;
mod engine;
mod h264;
mod iap;
pub mod session;
mod srp6a;
pub mod tlv8;

const DETECT: &[u8] = &[0xff, 0x55, 2, 0, 0xee, 0x10];
const MAX: usize = 65535;
static ACTIVE: Mutex<Option<Link>> = Mutex::new(None);
struct Offer {
    bytes: Vec<u8>,
    reply: Vec<u8>,
    control: u8,
    sent: Option<std::time::Instant>,
    retries: u8,
}
struct Link {
    generation: u32,
    pending: Vec<u8>,
    offer: Option<Offer>,
    sequence: u8,
    last_echo: Option<std::time::Instant>,
    written: bool,
    before_write: usize,
    ack: Vec<u8>,
}
fn checksum(s: &[u8]) -> u8 {
    s.iter().fold(0u8, |a, b| a.wrapping_sub(*b))
}
fn word(s: &[u8]) -> usize {
    u16::from_be_bytes([s[0], s[1]]) as usize
}

impl Offer {
    fn due(&mut self) -> Result<bool, i32> {
        let interval = word(&self.bytes[13..]);
        let limit = self.bytes[17];
        if limit == 0
            || !self.sent.is_some_and(|at| {
                at.elapsed().as_millis()
                    >= if interval == 0 {
                        4000
                    } else {
                        interval as u128
                    }
            })
        {
            return Ok(false);
        }
        if self.retries >= limit {
            return Err(-5);
        }
        self.retries += 1;
        self.sent = None;
        Ok(true)
    }
}
impl Link {
    fn syn(&mut self, packet: &[u8]) -> Result<Vec<u8>, i32> {
        if let Some(old) = &mut self.offer {
            if old.bytes == packet {
                old.sent = None;
                return Ok(old.reply.clone());
            }
        }
        let p = &packet[9..packet.len() - 1];
        if p.len() < 13
            || (p.len() - 10) % 3 != 0
            || p[0] != 1
            || !(1..=127).contains(&p[1])
            || word(&p[2..]) < packet.len().max(24)
            || packet[7] != 0
        {
            return Err(-3);
        }
        let mut seen = [false; 256];
        let mut control = 0;
        for desc in p[10..].chunks_exact(3) {
            let id = desc[0] as usize;
            if seen[id] || (id == 0 && desc[1] == 0) {
                return Err(-3);
            }
            seen[id] = true;
            if desc[1] == 0 {
                if control != 0 || desc[2] > 3 {
                    return Err(-3);
                }
                control = desc[0];
            }
        }
        if control == 0 {
            return Err(-3);
        }
        self.sequence = self.sequence.wrapping_add(1);
        // Reserved link-session aliases are not negotiable data channels.
        let mut reply = packet[..19].to_vec();
        for desc in p[10..].chunks_exact(3).filter(|d| d[0] != 0) {
            reply.extend_from_slice(desc);
        }
        reply.push(0);
        let length = reply.len() as u16;
        reply[2..4].copy_from_slice(&length.to_be_bytes());
        reply[4] = 0xc0;
        reply[5] = self.sequence;
        reply[6] = packet[5];
        reply[8] = checksum(&reply[..8]);
        let end = reply.len() - 1;
        let body = &mut reply[9..end];
        body[1] = 127;
        body[2..4].copy_from_slice(&u16::MAX.to_be_bytes());
        // Passive negotiation echoes the peer's timers and retry count,
        // including zero. Offer::due and Protocol::begin use that same proposal.
        reply[end] = checksum(&reply[9..end]);
        self.offer = Some(Offer {
            bytes: packet.to_vec(),
            reply: reply.clone(),
            control,
            sent: None,
            retries: 0,
        });
        self.written = false;
        self.before_write = self.pending.len();
        Ok(reply)
    }

    // Return at most one output per call. Caller drains again after sppWriteAsync completes.
    fn next(&mut self, input: &[u8]) -> Result<(i32, Vec<u8>), i32> {
        if self.pending.len() + input.len() > 2 * MAX {
            return Err(-2);
        }
        self.pending.extend_from_slice(input);
        loop {
            let b = &self.pending;
            if b.len() < 2 {
                return Ok((0, vec![]));
            }
            if b.starts_with(&DETECT[..2]) {
                if b.len() < 6 {
                    return Ok((0, vec![]));
                }
                if !b.starts_with(DETECT) {
                    return Err(-2);
                }
                self.pending.drain(..6);
                self.before_write = 0;
                self.offer = None;
                self.written = false;
                if self
                    .last_echo
                    .is_some_and(|t| t.elapsed().as_millis() < 250)
                {
                    continue;
                }
                self.last_echo = Some(std::time::Instant::now());
                return Ok((1, DETECT.to_vec()));
            }
            if !b.starts_with(&[0xff, 0x5a]) {
                return Err(-6);
            }
            if b.len() < 9 {
                return Ok((0, vec![]));
            }
            let n = word(&b[2..]);
            if n < 9 || n == 10 || checksum(&b[..9]) != 0 {
                return Err(-7);
            }
            if b.len() < n {
                return Ok((0, vec![]));
            }
            if checksum(&b[9..n]) != 0 {
                return Err(-8);
            }
            // An ACK split across a SYN-ACK write inherits the arrival
            // side of its first byte, even when only its prefix was buffered.
            let early = self.before_write != 0;
            self.before_write = self.before_write.saturating_sub(n);
            let frame: Vec<_> = self.pending.drain(..n).collect();
            match frame[4] {
                0x80 if n > 10 => return Ok((2, self.syn(&frame)?)),
                0x40 if self.written && !early => {
                    let peer = self.offer.as_ref().ok_or(-4)?;
                    let seq = peer.bytes[5];
                    let bare = n == 9 && frame[7] == 0 && frame[5] == seq;
                    let data =
                        n > 10 && frame[7] == peer.control && frame[5] == seq.wrapping_add(1);
                    if frame[6] != self.sequence || !(bare || data) {
                        return Err(-4);
                    }
                    // Preserve a data-bearing ACK and coalesced input for the authorized engine.
                    self.ack = frame;
                    return Ok((3, vec![]));
                }
                0x10 => return Err(-9),
                0x40 => return Err(-10),
                _ => return Err(-4),
            }
        }
    }
}

#[no_mangle]
pub extern "C" fn hp_begin(g: u32) -> bool {
    if g == 0 {
        return false;
    }
    let Ok(mut guard) = ACTIVE.lock() else {
        return false;
    };
    if guard.is_some() {
        return false;
    }
    *guard = Some(Link {
        generation: g,
        pending: vec![],
        offer: None,
        sequence: 99,
        last_echo: None,
        written: false,
        before_write: 0,
        ack: vec![],
    });
    true
}
#[no_mangle]
pub extern "C" fn hp_end(g: u32) {
    accessory::cancel(g);
    if let Ok(mut guard) = ACTIVE.lock() {
        if guard.as_ref().is_some_and(|v| v.generation == g) {
            *guard = None;
        }
    }
}
/// Caller owns non-overlapping buffers throughout this synchronous call.
/// A zero length input after a reply means the transport finished writing it.
#[no_mangle]
pub unsafe extern "C" fn hp_ingest(
    g: u32,
    input: *const u8,
    n: usize,
    out: *mut u8,
    capacity: usize,
) -> i32 {
    if n > MAX || (n > 0 && input.is_null()) || out.is_null() || capacity < MAX + 1 {
        return -2;
    }
    let Ok(mut guard) = ACTIVE.lock() else {
        return -1;
    };
    let Some(link) = guard.as_mut().filter(|l| l.generation == g) else {
        return -1;
    };
    if !link.ack.is_empty() {
        return -4;
    }
    // Bytes already queued before the write cannot acknowledge that write.
    if n == 0 && link.offer.is_some() {
        let offer = link.offer.as_mut().unwrap();
        if link.written && offer.sent.is_some() {
            match offer.due() {
                Ok(true) => {
                    *out = 4;
                    std::ptr::copy_nonoverlapping(
                        offer.reply.as_ptr(),
                        out.add(1),
                        offer.reply.len(),
                    );
                    return offer.reply.len() as i32 + 1;
                }
                Err(e) => return e,
                _ => (),
            }
        } else {
            offer.sent = Some(std::time::Instant::now());
        }
        link.written = true;
    }
    let bytes = if n == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(input, n)
    };
    match link.next(bytes) {
        Ok((code, data)) => {
            *out = code as u8;
            std::ptr::copy_nonoverlapping(data.as_ptr(), out.add(1), data.len());
            data.len() as i32 + 1
        }
        Err(e) => {
            *guard = None;
            e
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn hp_avcc_matches(data: *const u8, n: usize, w: u32, h: u32) -> bool {
    !data.is_null()
        && n > 0
        && n <= MAX
        && h264::avcc_dimensions(std::slice::from_raw_parts(data, n)) == Some((w, h))
}

mod audio_formats;
mod bplist;
mod hid;
mod mdns;
mod modes;
mod rtsp;
pub mod runtime;
mod streams;
mod wire;
