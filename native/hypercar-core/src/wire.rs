//! GPL-3.0 HyperCar .699 wire primitives, extracted without platform diagnostics.
use crate::crypto::{chacha_open, chacha_seal, nonce64};
pub const CIPHER_MAX_PAYLOAD: usize = 1422;

const HEADER_SIZE: usize = 2;
const TAG_SIZE: usize = 16;
/// 控制通道密文帧编解码（每方向独立密钥与计数器）。
pub struct ControlCipher {
    read_key: [u8; 32],
    write_key: [u8; 32],
    read_counter: u64,
    write_counter: u64,
}

impl ControlCipher {
    pub fn new(read_key: [u8; 32], write_key: [u8; 32]) -> Self {
        Self {
            read_key,
            write_key,
            read_counter: 0,
            write_counter: 0,
        }
    }

    /// 明文 → 密文帧序列（按 1422B 分片，每片独立封帧）。
    #[cfg(test)]
    pub fn encrypt(&mut self, plaintext: &[u8]) -> Vec<u8> {
        let (wire, counter) = self.preview_encrypt(plaintext);
        self.commit_encrypt(counter);
        wire
    }

    pub(crate) fn preview_encrypt(&self, plaintext: &[u8]) -> (Vec<u8>, u64) {
        let mut out = Vec::with_capacity(plaintext.len() + 32);
        let mut offset = 0usize;
        let mut counter = self.write_counter;
        loop {
            let end = (offset + CIPHER_MAX_PAYLOAD).min(plaintext.len());
            let chunk = &plaintext[offset..end];
            let header = [
                (chunk.len() & 0xFF) as u8,
                ((chunk.len() >> 8) & 0xFF) as u8,
            ];
            let sealed = chacha_seal(&self.write_key, &nonce64(counter), chunk, &header);
            out.extend_from_slice(&header);
            out.extend_from_slice(&sealed);
            counter = counter.wrapping_add(1);
            if end >= plaintext.len() {
                break;
            }
            offset = end;
        }
        (out, counter)
    }

    pub(crate) fn commit_encrypt(&mut self, counter: u64) {
        self.write_counter = counter;
    }

    /// 从 buffer 里解出所有完整密文帧的明文拼接；返回 (明文, 已消费字节数)。
    /// 单帧 tag 校验失败视为通道被污染，返回 Err。
    pub fn decrypt(&mut self, buffer: &[u8]) -> Result<(Vec<u8>, usize), String> {
        let mut out = Vec::with_capacity(buffer.len());
        let mut offset = 0usize;
        while buffer.len() - offset >= HEADER_SIZE {
            let len = (buffer[offset] as usize) | ((buffer[offset + 1] as usize) << 8);
            if len == 0 || len > CIPHER_MAX_PAYLOAD {
                return Err("invalid control frame".into());
            }
            let frame_end = offset + HEADER_SIZE + len + TAG_SIZE;
            if buffer.len() < frame_end {
                break;
            }
            let aad = &buffer[offset..offset + HEADER_SIZE];
            let sealed = &buffer[offset + HEADER_SIZE..frame_end];
            let plain = chacha_open(&self.read_key, &nonce64(self.read_counter), sealed, aad)
                .map_err(|e| format!("控制通道解密失败: {e}"))?;
            out.extend_from_slice(&plain);
            self.read_counter = self.read_counter.wrapping_add(1);
            offset = frame_end;
        }
        Ok((out, offset))
    }
}

const HEADER_LEN: usize = 128;
const RTP_HEADER_LEN: usize = 12;
const NONCE_TAIL_LEN: usize = 8;
const SYNC_PACKET_LEN: usize = 20;
pub fn ntp_be(nanos: u64) -> [u8; 8] {
    let secs = nanos / 1_000_000_000;
    let frac_nanos = nanos % 1_000_000_000;
    let frac = (frac_nanos << 32) / 1_000_000_000;
    let packed = ((secs & 0xFFFF_FFFF) << 32) | (frac & 0xFFFF_FFFF);
    packed.to_be_bytes()
}
pub fn build_header(opcode: u8, body_len: usize, ntp_le: &[u8; 8]) -> [u8; HEADER_LEN] {
    let mut header = [0u8; HEADER_LEN];
    header[0..4].copy_from_slice(&(body_len as u32).to_le_bytes());
    header[4] = opcode;
    header[8..16].copy_from_slice(ntp_le);
    header
}

/// pts（微秒）→ NTP 32.32，按 LE 存进头部 params[0]。
///
/// 参考实现 VideoSender.buildHeader 把 NTP 64 位按小端逐字节写进 [8..16)；
/// `ntp_be` 出的是大端序，反转即得 LE 编码。
pub fn ntp_le_from_us(pts_us: u64) -> [u8; 8] {
    let mut be = ntp_be(pts_us.saturating_mul(1_000));
    be.reverse();
    be
}

/// 按 00 00 00 01 / 00 00 01 起始码切分 AnnexB 码流为 NAL 载荷列表（不含起始码）。
/// 无起始码时：非空输入整体视为一个 NAL（对齐参考实现 splitAnnexB）。
pub fn annexb_nals(data: &[u8]) -> Vec<&[u8]> {
    let mut starts: Vec<usize> = Vec::new();
    let mut index = 0;
    while index + 3 < data.len() {
        if data[index] == 0 && data[index + 1] == 0 {
            if data[index + 2] == 1 {
                starts.push(index);
                index += 3;
                continue;
            }
            if index + 3 < data.len() && data[index + 2] == 0 && data[index + 3] == 1 {
                starts.push(index);
                index += 4;
                continue;
            }
        }
        index += 1;
    }
    if starts.is_empty() {
        if !data.is_empty() {
            return vec![data];
        }
        return Vec::new();
    }
    let mut units = Vec::with_capacity(starts.len());
    for (unit, &start) in starts.iter().enumerate() {
        let prefix = if data[start + 2] == 1 { 3 } else { 4 };
        let body_start = start + prefix;
        let body_end = if unit + 1 < starts.len() {
            starts[unit + 1]
        } else {
            data.len()
        };
        if body_end > body_start {
            units.push(&data[body_start..body_end]);
        }
    }
    units
}

/// H.264 NAL 类型（首字节低 5 位）；空切片返回 0。
pub fn nal_type(nal: &[u8]) -> u8 {
    if nal.is_empty() {
        0
    } else {
        nal[0] & 0x1F
    }
}

/// 组 avcC 记录（语义同 VideoSender 的 avcC 组装）：
/// `1, profile, compat, level, 0xFF, 0xE1, spsLenBE, sps, 1, ppsLenBE, pps`。
/// SPS 不足 4 字节或 PPS 为空时返回空 Vec（调用方跳过 config）。
pub fn build_avcc(sps: &[u8], pps: &[u8]) -> Vec<u8> {
    if sps.len() < 4 || pps.is_empty() {
        return Vec::new();
    }
    let mut avcc = Vec::with_capacity(11 + sps.len() + pps.len());
    avcc.push(1);
    avcc.push(sps[1]); // profile
    avcc.push(sps[2]); // compat
    avcc.push(sps[3]); // level
    avcc.push(0xFF); // 6 位保留 + 2 位长度尺寸-1（4 字节）
    avcc.push(0xE1); // 3 位保留 + 5 位 SPS 数
    avcc.extend_from_slice(&(sps.len() as u16).to_be_bytes());
    avcc.extend_from_slice(sps);
    avcc.push(1);
    avcc.extend_from_slice(&(pps.len() as u16).to_be_bytes());
    avcc.extend_from_slice(pps);
    avcc
}

pub(crate) fn seal_audio_rtp(
    key: &[u8; 32],
    nonce: u64,
    header: &[u8; RTP_HEADER_LEN],
    payload: &[u8],
) -> Vec<u8> {
    let sealed = chacha_seal(key, &nonce64(nonce), payload, &header[4..12]);
    let mut wire = Vec::with_capacity(RTP_HEADER_LEN + sealed.len() + NONCE_TAIL_LEN);
    wire.extend_from_slice(header);
    wire.extend_from_slice(&sealed);
    wire.extend_from_slice(&nonce.to_le_bytes());
    wire
}

/// R14G17 RTCPTimeAnnouncePacket marks the first successful send.
/// The RTCP length counts 32-bit words minus one, followed by the RTP/NTP anchors.
pub(crate) fn build_sync_packet_for_frames(
    first: bool,
    rtp_ts: u32,
    ntp_nanos: u64,
    sample_frames: u32,
) -> Vec<u8> {
    let mut packet = vec![0u8; SYNC_PACKET_LEN];
    packet[0] = if first { 0x90 } else { 0x80 };
    packet[1] = 0xD4;
    packet[2..4].copy_from_slice(&((SYNC_PACKET_LEN / 4 - 1) as u16).to_be_bytes());
    packet[4..8].copy_from_slice(&rtp_ts.to_be_bytes());
    packet[8..16].copy_from_slice(&ntp_be(ntp_nanos));
    let next = rtp_ts.wrapping_add(sample_frames);
    packet[16..20].copy_from_slice(&next.to_be_bytes());
    packet
}

/// 曾错用 Control-Salt 派生 → 事件通道解密必失败 → 触摸/命令全丢。
pub fn derive_event_keys(shared: &[u8; 32]) -> ([u8; 32], [u8; 32]) {
    let write: [u8; 32] =
        crate::crypto::hkdf_sha512(shared, b"Events-Salt", b"Events-Read-Encryption-Key", 32)
            .try_into()
            .unwrap();
    let read: [u8; 32] =
        crate::crypto::hkdf_sha512(shared, b"Events-Salt", b"Events-Write-Encryption-Key", 32)
            .try_into()
            .unwrap();
    (read, write)
}

/// 屏幕/音频流密钥：HKDF-SHA512(shared, "DataStream-Salt<connId>", "DataStream-Output-Encryption-Key")。
pub fn stream_key(shared: &[u8; 32], conn_id: u64) -> [u8; 32] {
    let salt = format!("DataStream-Salt{conn_id}");
    crate::crypto::hkdf_sha512(
        shared,
        salt.as_bytes(),
        b"DataStream-Output-Encryption-Key",
        32,
    )
    .try_into()
    .unwrap()
}
