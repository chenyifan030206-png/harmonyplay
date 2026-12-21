//! Adapted from HyperCar .699 pairing.rs and auth_setup.rs, GPL-3.0.
//! Authenticated, already-enrolled receivers only. No key generation for persistent identity.
use crate::{
    crypto::{self, Aes128CtrStream, X25519KeyPair},
    tlv8::{self, Item},
};
use sha1::{Digest, Sha1};

/// Provided exclusively by the authorized integration. No ArkTS setter or software fallback.
pub trait AuthorizedProvider {
    fn authorized_identifier(&self) -> Result<&[u8], String>;
    fn sign_controller_proof(&self, data: &[u8]) -> Result<[u8; 64], String>;
    fn receiver(&self) -> Result<(&[u8], [u8; 32]), String>;
    fn verify_mfi_sap(
        &self,
        certificate: &[u8],
        transcript: &[u8],
        signature: &[u8],
    ) -> Option<bool>;
    fn current(&self, generation: u32) -> bool;
    /// The approved accessory engine owns link reassembly, proof and ACK windows.
    /// Queue operations are bounded and non-blocking. None means no pending output.
    fn wifi_rx(&self, generation: u32, event_channel: bool, fragment: &[u8]) -> Result<(), String>;
    fn wifi_tx(&self, generation: u32) -> Result<Option<Vec<u8>>, String>;
    fn wifi_written(&self, generation: u32, packet: &[u8]) -> Result<(), String>;
    /// Must include any Wi-Fi accessory proof required by this profile.
    fn media_authorized(&self, generation: u32) -> bool;
}
/// Must use the current leased transport. Reject non-200 status before returning a body.
pub trait ControlTransport {
    fn secure(&mut self, read: [u8; 32], write: [u8; 32]) -> Result<(), String>;
    fn exchange(&mut self, path: &str, body: &[u8]) -> Result<Vec<u8>, String>;
}
fn strict_tlv(raw: &[u8]) -> Result<std::collections::HashMap<u8, Vec<u8>>, String> {
    if raw.len() > 131072 {
        return Err("oversized TLV".into());
    }
    let mut seen = [false; 256];
    let mut previous = None;
    let mut i = 0;
    while i < raw.len() {
        if i + 2 > raw.len() {
            return Err("short TLV".into());
        }
        let tag = raw[i] as usize;
        let n = raw[i + 1] as usize;
        if (seen[tag] && previous != Some((tag, 255))) || i + 2 + n > raw.len() {
            return Err("invalid TLV".into());
        }
        seen[tag] = true;
        previous = Some((tag, n));
        i += 2 + n;
    }
    Ok(tlv8::decode(raw))
}
struct SapProof<'a> {
    certificate: &'a [u8],
    transcript: [u8; 64],
    signature: Vec<u8>,
}

fn decode<'a>(key: &X25519KeyPair, body: &'a [u8]) -> Result<SapProof<'a>, String> {
    if body.len() < 40 || body.len() > 131072 {
        return Err("invalid SAP response size".into());
    }
    let peer: [u8; 32] = body[..32].try_into().unwrap();
    let cert_len = u32::from_be_bytes(body[32..36].try_into().unwrap()) as usize;
    let sig_offset = 36usize
        .checked_add(cert_len)
        .filter(|n| *n <= body.len() - 4)
        .ok_or("invalid SAP certificate length")?;
    let sig_len = u32::from_be_bytes(body[sig_offset..sig_offset + 4].try_into().unwrap()) as usize;
    if cert_len == 0
        || cert_len > 65536
        || sig_len == 0
        || sig_len > 8192
        || sig_offset + 4 + sig_len != body.len()
    {
        return Err("invalid SAP signature envelope".into());
    }
    let shared = key.shared(&peer);
    if shared == [0; 32] {
        return Err("invalid SAP peer public key".into());
    }
    let derive = |salt: &[u8]| -> [u8; 16] {
        let mut hash = Sha1::new();
        hash.update(salt);
        hash.update(shared);
        hash.finalize()[..16].try_into().unwrap()
    };
    let mut signature = body[sig_offset + 4..].to_vec();
    Aes128CtrStream::new(&derive(b"AES-KEY"), &derive(b"AES-IV")).apply_keystream(&mut signature);
    let mut transcript = [0; 64];
    transcript[..32].copy_from_slice(&peer);
    transcript[32..].copy_from_slice(&key.public);
    Ok(SapProof {
        certificate: &body[36..sig_offset],
        transcript,
        signature,
    })
}

pub(crate) const M2_SIGNATURE_MISMATCH: &str = "pair-verify M2 receiver signature mismatch";
pub(crate) const RECEIVER_PROOF_REJECTED: &str = "invalid receiver identity proof";

/// 控制通道密钥：write_key 是我们**发出**方向，read_key 是我们**接收**方向
/// （对照接收端实现：接收端 readKey = "Control-Write-…"，即我们发出的方向）。

pub struct ControlKeys {
    pub write_key: [u8; 32],
    pub read_key: [u8; 32],
    pub shared_secret: [u8; 32],
    pub receiver: ReceiverProof,
}

pub struct ReceiverProof {
    pub identifier: Vec<u8>,
    signed: Vec<u8>,
    signature: Vec<u8>,
}

impl ReceiverProof {
    pub(crate) fn new(identifier: Vec<u8>, signed: Vec<u8>, signature: Vec<u8>) -> Self {
        Self {
            identifier,
            signed,
            signature,
        }
    }

    pub fn verifies(&self, public_key: &[u8; 32]) -> bool {
        <&[u8; 64]>::try_from(self.signature.as_slice())
            .is_ok_and(|signature| crypto::ed25519_verify(public_key, &self.signed, signature))
    }
}

/// Receiver pin, identifier, M2 signature, M4, SAP chain and transcript are all mandatory here.
pub fn verify_session<T: ControlTransport>(
    generation: u32,
    provider: &dyn AuthorizedProvider,
    transport: &mut T,
    log: &dyn Fn(&str),
) -> Result<ControlKeys, String> {
    if generation == 0 || !provider.current(generation) {
        return Err("stale session".into());
    }
    let (expected_id, pin) = provider.receiver()?;
    let keys = pair(provider, transport, expected_id, pin, generation, log)?;
    if !provider.current(generation) {
        return Err("stale session".into());
    }
    transport.secure(keys.read_key, keys.write_key)?;
    let key = X25519KeyPair::generate();
    let mut request = vec![1];
    request.extend_from_slice(&key.public);
    let body = transport.exchange("/auth-setup", &request)?;
    let proof = decode(&key, &body)?;
    let verified = provider.verify_mfi_sap(proof.certificate, &proof.transcript, &proof.signature);
    if verified != Some(true) || !provider.current(generation) {
        return Err("MFi-SAP rejected or unavailable".into());
    }
    Ok(keys)
}
fn pair<T: ControlTransport>(
    provider: &dyn AuthorizedProvider,
    transport: &mut T,
    expected_id: &[u8],
    pin: [u8; 32],
    generation: u32,
    log: &dyn Fn(&str),
) -> Result<ControlKeys, String> {
    // M1: 临时 X25519 公钥
    let ephemeral = X25519KeyPair::generate();
    let request = tlv8::encode(&[
        Item {
            t: tlv8::TYPE_STATE,
            v: vec![1],
        },
        Item {
            t: tlv8::TYPE_PUBLIC_KEY,
            v: ephemeral.public.to_vec(),
        },
    ]);
    let m2 = strict_tlv(&transport.exchange("/pair-verify", &request)?)?;
    validate_pair_reply("pair-verify", &m2, 2)?;
    let receiver_ephemeral_bytes = m2
        .get(&tlv8::TYPE_PUBLIC_KEY)
        .ok_or_else(|| "pair-verify M2 缺少 publicKey".to_string())?;
    let receiver_ephemeral: [u8; 32] = receiver_ephemeral_bytes
        .as_slice()
        .try_into()
        .map_err(|_| "pair-verify M2 临时公钥长度非 32 字节".to_string())?;
    let encrypted = m2
        .get(&tlv8::TYPE_ENCRYPTED_DATA)
        .ok_or_else(|| "pair-verify M2 缺少 encryptedData".to_string())?;

    // Classify only a well-formed, decrypted signature mismatch for the bounded retry.
    let reject_proof = |category, reason| {
        log(&format!(
            "pair-verify M2: receiver proof rejected category={category} reason={reason}"
        ));
        RECEIVER_PROOF_REJECTED.to_owned()
    };
    let shared = ephemeral.shared(&receiver_ephemeral);
    if shared == [0; 32] {
        return Err(reject_proof("decrypt_failed", "x25519_zero_shared_secret"));
    }
    let encryption_key = crypto::hkdf_sha512(
        &shared,
        b"Pair-Verify-Encrypt-Salt",
        b"Pair-Verify-Encrypt-Info",
        32,
    );
    let inner_bytes = crypto::chacha_open(
        &encryption_key,
        &crypto::nonce_label("PV-Msg02"),
        encrypted,
        &[],
    )
    .map_err(|_| reject_proof("decrypt_failed", "aead_open"))?;
    let inner = strict_tlv(&inner_bytes)?;
    let receiver_id = inner
        .get(&tlv8::TYPE_IDENTIFIER)
        .filter(|id| !id.is_empty() && id.len() <= 256)
        .ok_or_else(|| reject_proof("identity_fields_invalid", "receiver_identifier"))?;
    let receiver_signature = inner
        .get(&tlv8::TYPE_SIGNATURE)
        .ok_or_else(|| reject_proof("identity_fields_invalid", "receiver_signature_missing"))?;

    let mut signed =
        Vec::with_capacity(receiver_ephemeral.len() + receiver_id.len() + ephemeral.public.len());
    signed.extend_from_slice(&receiver_ephemeral);
    signed.extend_from_slice(receiver_id);
    signed.extend_from_slice(&ephemeral.public);
    let receiver = ReceiverProof::new(receiver_id.clone(), signed, receiver_signature.clone());
    if receiver_signature.len() != 64 {
        return Err(reject_proof(
            "identity_fields_invalid",
            "receiver_signature_length",
        ));
    }
    {
        let static_public = &pin;
        if !receiver.verifies(static_public) {
            log("pair-verify M2: receiver proof rejected category=signature_invalid reason=receiver_signature_mismatch");

            return Err(M2_SIGNATURE_MISMATCH.into());
        }
        if expected_id != receiver.identifier.as_slice() {
            return Err(reject_proof(
                "identity_fields_invalid",
                "setup_identifier_mismatch",
            ));
        }
        log("pair-verify: receiver signature verified");
    }

    // M3: 我们的长期签名（临时公钥 || 控制器 ID || 接收端临时公钥）
    let identifier_bytes = provider.authorized_identifier()?;
    if identifier_bytes.is_empty() || identifier_bytes.len() > 256 {
        return Err("invalid authorized id".into());
    }
    let mut signed = Vec::with_capacity(
        ephemeral.public.len() + identifier_bytes.len() + receiver_ephemeral.len(),
    );
    signed.extend_from_slice(&ephemeral.public);
    signed.extend_from_slice(identifier_bytes);
    signed.extend_from_slice(&receiver_ephemeral);
    if !provider.current(generation) {
        return Err("stale session".into());
    }
    let signature = provider.sign_controller_proof(&signed)?;
    let sub = tlv8::encode(&[
        Item {
            t: tlv8::TYPE_IDENTIFIER,
            v: identifier_bytes.to_vec(),
        },
        Item {
            t: tlv8::TYPE_SIGNATURE,
            v: signature.to_vec(),
        },
    ]);
    let request = tlv8::encode(&[
        Item {
            t: tlv8::TYPE_STATE,
            v: vec![3],
        },
        Item {
            t: tlv8::TYPE_ENCRYPTED_DATA,
            v: crypto::chacha_seal(&encryption_key, &crypto::nonce_label("PV-Msg03"), &sub, &[]),
        },
    ]);
    let m4 = strict_tlv(&transport.exchange("/pair-verify", &request)?)?;
    validate_pair_reply("pair-verify", &m4, 4)?;
    log("pair-verify: M4 accepted, control keys derived");

    // 方向对照接收端实现：接收端 readKey="Control-Write-…"（即我们发出的方向）
    let write_key: [u8; 32] = crypto::hkdf_sha512(
        &shared,
        b"Control-Salt",
        b"Control-Write-Encryption-Key",
        32,
    )
    .try_into()
    .map_err(|_| "控制通道写密钥派生长度异常".to_string())?;
    let read_key: [u8; 32] =
        crypto::hkdf_sha512(&shared, b"Control-Salt", b"Control-Read-Encryption-Key", 32)
            .try_into()
            .map_err(|_| "控制通道读密钥派生长度异常".to_string())?;
    Ok(ControlKeys {
        write_key,
        read_key,
        shared_secret: shared,
        receiver,
    })
}
fn validate_pair_reply(
    operation: &str,
    reply: &std::collections::HashMap<u8, Vec<u8>>,
    expected: u8,
) -> Result<(), String> {
    if let Some(error) = reply.get(&tlv8::TYPE_ERROR) {
        return Err(format!(
            "{operation} M{expected} 接收端拒绝：error={:?}",
            error
        ));
    }
    if reply.get(&tlv8::TYPE_STATE).map(Vec::as_slice) != Some(&[expected][..]) {
        return Err(format!("{operation} M{expected} 状态无效"));
    }
    Ok(())
}
