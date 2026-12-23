//! Worker-owned surface, encoder output, timing, screen TCP and real-time PCM RTP.
use crate::{
    crypto, h264,
    runtime::{Lease, Result},
    wire,
};
use std::{
    collections::VecDeque,
    ffi::c_void,
    io::{ErrorKind, Write},
    net::{TcpStream, UdpSocket},
    time::{Duration, Instant},
};
fn clock() -> Result<u64> {
    let mut t = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut t) } != 0 {
        return Err(-9);
    }
    Ok(t.tv_sec as u64 * 1_000_000_000 + t.tv_nsec as u64)
}
pub fn timing(l: &Lease, s: &UdpSocket) -> Result<()> {
    let mut b = [0; 33];
    for _ in 0..8 {
        match s.recv_from(&mut b) {
            Ok((32, peer)) if l.matches(peer) && b[..4] == [128, 210, 0, 7] => {
                let t = clock()?;
                l.check()?;
                let mut reply = [0; 32];
                reply[..4].copy_from_slice(&[128, 211, 0, 7]);
                reply[8..16].copy_from_slice(&b[24..32]);
                reply[16..24].copy_from_slice(&wire::ntp_be(t));
                reply[24..].copy_from_slice(&wire::ntp_be(clock()?));
                if s.send_to(&reply, peer).ok() != Some(32) {
                    return Err(-3);
                }
            }
            Ok(_) => (),
            Err(e) if e.kind() == ErrorKind::WouldBlock => break,
            Err(_) => return Err(-3),
        }
    }
    Ok(())
}
#[repr(C)]
#[derive(Default)]
struct Unit {
    pts: i64,
    data: *const u8,
    n: usize,
    config: *const u8,
    len: usize,
    key: bool,
}
extern "C" {
    fn hp_source(g: u32, w: u32, h: u32, fps: u32, mode: u32) -> *mut c_void;
    fn hp_draw(p: *mut c_void, focus: u32, player: u32, idr: bool) -> bool;
    fn hp_take(p: *mut c_void, pcm: bool, unit: *mut Unit) -> i32;
    fn hp_close_source(p: *mut c_void);
}
struct Source(*mut c_void);
impl Drop for Source {
    fn drop(&mut self) {
        unsafe { hp_close_source(self.0) }
    }
}
impl Source {
    fn take(&mut self, pcm: bool) -> Result<Option<(u64, bool, &[u8], &[u8])>> {
        let mut u = Unit::default();
        match unsafe { hp_take(self.0, pcm, &mut u) } {
            0 => Ok(None),
            1 if u.pts >= 0
                && u.n > 0
                && u.n <= 2097152
                && !u.data.is_null()
                && u.len <= 2097152 =>
            {
                // C++ keeps this unit alive until the next mutable call on this source.
                let data = unsafe { std::slice::from_raw_parts(u.data, u.n) };
                let cfg = if u.len == 0 {
                    &[][..]
                } else if u.config.is_null() {
                    return Err(-9);
                } else {
                    unsafe { std::slice::from_raw_parts(u.config, u.len) }
                };
                Ok(Some((u.pts as u64, u.key, data, cfg)))
            }
            _ => Err(-9),
        }
    }
}
pub struct Audio {
    data: UdpSocket,
    control: UdpSocket,
    key: [u8; 32],
    queue: VecDeque<u8>,
    counter: u64,
    stamp: u32,
    anchor: u64,
    sync: u64,
}
impl Audio {
    pub fn new(data: UdpSocket, control: UdpSocket, key: [u8; 32]) -> Self {
        Self {
            data,
            control,
            key,
            queue: VecDeque::new(),
            counter: 0,
            stamp: 0,
            anchor: 0,
            sync: 0,
        }
    }
    fn append(&mut self, pts: u64, pcm: &[u8]) -> Result<()> {
        if pcm.len() % 4 != 0 || pcm.len() > 65536 {
            return Err(-10);
        }
        let expected = self.anchor + self.queue.len() as u64 * 1_000_000 / 192000;
        if self.anchor == 0
            || expected.abs_diff(pts) > 80000
            || self.queue.len() + pcm.len() > 65536
        {
            self.queue.clear();
            self.anchor = pts;
            self.stamp = (pts as u128 * 48 / 1000) as u32;
            self.sync = 0
        }
        for pair in pcm.chunks_exact(2) {
            self.queue.extend([pair[1], pair[0]])
        }
        Ok(())
    }
    fn pump(&mut self, l: &Lease) -> Result<()> {
        for _ in 0..4 {
            if self.queue.len() < 1408 {
                break;
            }
            let now = clock()?;
            if self.anchor > now / 1000 + 30000 {
                return Err(-10);
            }
            if now / 1000 + 4000 < self.anchor {
                break;
            }
            if now / 1000 > self.anchor + 250000 {
                self.queue.clear();
                self.anchor = 0;
                break;
            }
            l.check()?;
            if !l.h.provider.media_authorized(l.h.generation) {
                return Err(-12);
            }
            let mut header = [0; 12];
            header[0] = 128;
            header[1] = 100 | if self.counter == 0 { 128 } else { 0 };
            header[2..4].copy_from_slice(&(self.counter as u16).to_be_bytes());
            header[4..8].copy_from_slice(&self.stamp.to_be_bytes());
            let b = wire::seal_audio_rtp(
                &self.key,
                self.counter,
                &header,
                &self.queue.make_contiguous()[..1408],
            );
            if self.data.send(&b).ok() != Some(b.len()) {
                return Err(-10);
            }
            if self.counter == 0 {
                l.emit(11)
            }
            if self.sync == 0 || now - self.sync >= 1_000_000_000 {
                let sync = wire::build_sync_packet_for_frames(
                    self.sync == 0,
                    self.stamp,
                    self.anchor * 1000,
                    352,
                );
                if self.control.send(&sync).ok() != Some(sync.len()) {
                    return Err(-10);
                }
                self.sync = now
            }
            self.queue.drain(..1408);
            self.counter = self.counter.checked_add(1).ok_or(-10)?;
            self.anchor += 352_000_000 / 48000;
            self.stamp = self.stamp.wrapping_add(352)
        }
        Ok(())
    }
}
fn config(data: &[u8], size: (u32, u32)) -> Result<Vec<u8>> {
    let avcc = if data.first() == Some(&1) {
        data.to_vec()
    } else {
        let units = wire::annexb_nals(data);
        let param = |kind| {
            units
                .iter()
                .copied()
                .find(|n| wire::nal_type(n) == kind && n.len() <= 65535)
                .ok_or(-9)
        };
        wire::build_avcc(param(7)?, param(8)?)
    };
    if h264::avcc_dimensions(&avcc) != Some(size) {
        return Err(-9);
    }
    Ok(avcc)
}
fn encode(
    pts: u64,
    key: bool,
    data: &[u8],
    cfg: &[u8],
    size: (u32, u32),
    secret: &[u8; 32],
    counter: u64,
) -> Result<Vec<u8>> {
    let mut packet = Vec::new();
    if key {
        let avcc = config(cfg, size)?;
        let mut h = wire::build_header(1, avcc.len(), &[0; 8]);
        h[6] = 4;
        h[16..20].copy_from_slice(&(size.0 as f32).to_le_bytes());
        h[20..24].copy_from_slice(&(size.1 as f32).to_le_bytes());
        packet.extend(h);
        packet.extend(avcc)
    }
    let mut plain = Vec::new();
    let mut idr = false;
    let mut frame = false;
    let mut add = |nal: &[u8]| -> Result<()> {
        let kind = wire::nal_type(nal);
        if !(1..=23).contains(&kind) || nal[0] & 128 != 0 {
            return Err(-9);
        }
        if !matches!(kind, 7..=9) {
            idr |= kind == 5;
            frame |= kind <= 5;
            plain.extend((nal.len() as u32).to_be_bytes());
            plain.extend(nal)
        }
        Ok(())
    };
    if data.starts_with(&[0, 0, 1]) || data.starts_with(&[0, 0, 0, 1]) {
        for n in wire::annexb_nals(data) {
            add(n)?
        }
    } else {
        let mut rest = data;
        while !rest.is_empty() {
            let n = u32::from_be_bytes(rest.get(..4).ok_or(-9)?.try_into().unwrap()) as usize;
            add(rest.get(4..4 + n).ok_or(-9)?)?;
            rest = &rest[4 + n..]
        }
    }
    if !frame || key != idr || counter == 0 && !idr {
        return Err(-9);
    }
    let h = wire::build_header(0, plain.len() + 16, &wire::ntp_le_from_us(pts));
    packet.extend(h);
    packet.extend(crypto::chacha_seal(
        secret,
        &crypto::nonce64(counter),
        &plain,
        &h,
    ));
    Ok(packet)
}
pub struct Output {
    source: Source,
    video: TcpStream,
    key: [u8; 32],
    counter: u64,
    audio: Option<Audio>,
    size: (u32, u32),
    pending: Vec<u8>,
    offset: usize,
    last: Instant,
    first: Instant,
    recover: bool,
}
impl Output {
    pub fn new(
        l: &Lease,
        video: TcpStream,
        key: [u8; 32],
        audio: Option<Audio>,
        mode: u32,
        (w, h, fps): (u32, u32, u32),
    ) -> Result<Self> {
        l.check()?;
        let p = unsafe { hp_source(l.h.generation, w, h, fps, mode) };
        if p.is_null() {
            return Err(-9);
        }
        Ok(Self {
            source: Source(p),
            video,
            key,
            counter: 0,
            audio,
            size: (w, h),
            pending: vec![],
            offset: 0,
            last: Instant::now(),
            first: Instant::now(),
            recover: false,
        })
    }
    pub fn sent_media(&self) -> bool {
        self.counter >= 2 && !self.recover && self.audio.as_ref().is_none_or(|a| a.counter > 0)
    }
    pub fn pump(&mut self, l: &Lease, focus: u32, idr: bool) -> Result<bool> {
        if !l.active() {
            return Err(-2);
        }
        if !l.h.provider.media_authorized(l.h.generation) {
            return Err(-12);
        }
        if !unsafe { hp_draw(self.source.0, focus, l.player(), idr) } {
            return Err(-9);
        }
        if let Some(a) = &mut self.audio {
            if let Some((pts, _, data, _)) = self.source.take(true)? {
                a.append(pts, data)?
            }
            a.pump(l)?;
            if a.counter == 0 && self.first.elapsed() > Duration::from_secs(20) {
                return Err(-10);
            }
        }
        if self.pending.is_empty() {
            if self.recover && self.last.elapsed() > Duration::from_secs(3) {
                return Err(-9);
            }
            if let Some((pts, key, data, cfg)) = self.source.take(false)? {
                if self.recover && !key {
                    return Ok(false);
                }
                self.pending = encode(pts, key, data, cfg, self.size, &self.key, self.counter)?;
                if self.counter == 0 {
                    l.emit(9)
                }
                self.last = Instant::now();
                self.recover = false;
                l.check()?
            } else if self.last.elapsed()
                > Duration::from_secs(if self.counter == 0 { 30 } else { 8 })
            {
                return Err(-9);
            }
        }
        if !self.pending.is_empty() {
            l.check()?;
            if !l.h.provider.media_authorized(l.h.generation) {
                return Err(-12);
            }
            match self.video.write(&self.pending[self.offset..]) {
                Ok(0) => return Err(-9),
                Ok(n) => self.offset += n,
                Err(e) if e.kind() == ErrorKind::WouldBlock => (),
                Err(_) => return Err(-9),
            }
            if self.last.elapsed() > Duration::from_secs(2) {
                return Err(-9);
            }
            if self.offset == self.pending.len() {
                if self.counter == 0 {
                    l.emit(10)
                }
                self.counter = self.counter.checked_add(1).ok_or(-9)?;
                self.pending.clear();
                self.offset = 0;
                if self.last.elapsed() > Duration::from_millis(160) {
                    self.recover = true;
                    self.last = Instant::now();
                    l.emit(30);
                    if !unsafe { hp_draw(self.source.0, focus, l.player(), true) } {
                        return Err(-9);
                    }
                }
            }
        }
        Ok(self.counter > 0 && !self.recover)
    }
}
