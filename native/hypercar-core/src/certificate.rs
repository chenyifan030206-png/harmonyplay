//! Direct, pinned one-hop accessory policy from Mfi3AccessoryVerifier.kt (.699).
//! No OS trust store or peer-provided root may extend this set.
use cms::{cert::CertificateChoices, content_info::ContentInfo, signed_data::SignedData};
use p256::ecdsa::{signature::hazmat::PrehashVerifier, Signature, VerifyingKey};
use rsa::{pkcs8::DecodePublicKey, traits::PublicKeyParts, Pkcs1v15Sign, RsaPublicKey};
use sha1::Sha1;
use sha2::{Digest, Sha256};
use std::{collections::HashSet, time::SystemTime};
use x509_cert::{
    der::{Decode, Encode},
    ext::pkix::{BasicConstraints, KeyUsage},
    Certificate,
};

#[derive(Clone)]
pub enum Key {
    Ec(VerifyingKey),
    Rsa(RsaPublicKey),
}
impl Key {
    fn parse(c: &Certificate) -> Option<Self> {
        let der = c.tbs_certificate.subject_public_key_info.to_der().ok()?;
        if let Ok(k) = VerifyingKey::from_public_key_der(&der) {
            return Some(Self::Ec(k));
        }
        let k = RsaPublicKey::from_public_key_der(&der).ok()?;
        (1024..=4096)
            .contains(&k.n().bits())
            .then_some(Self::Rsa(k))
    }
    pub fn fingerprint(&self) -> [u8; 32] {
        use rsa::pkcs8::EncodePublicKey;
        match self {
            Self::Ec(k) => Sha256::digest(k.to_encoded_point(false).as_bytes()).into(),
            Self::Rsa(k) => {
                Sha256::digest(k.to_public_key_der().expect("validated RSA").as_bytes()).into()
            }
        }
    }
    pub fn challenge_len(&self) -> usize {
        match self {
            Self::Ec(_) => 32,
            Self::Rsa(_) => 20,
        }
    }
    pub fn verify(&self, digest: &[u8], raw: &[u8]) -> bool {
        if digest.len() != self.challenge_len() {
            return false;
        }
        match self {
            Self::Ec(k) => {
                Signature::from_slice(raw).is_ok_and(|sig| k.verify_prehash(digest, &sig).is_ok())
            }
            Self::Rsa(k) => {
                raw.len() == k.size() && k.verify(Pkcs1v15Sign::new::<Sha1>(), digest, raw).is_ok()
            }
        }
    }
    pub fn sap(&self, transcript: &[u8], sig: &[u8]) -> bool {
        transcript.len() == 64
            && match self {
                Self::Ec(_) => self.verify(&Sha256::digest(transcript), sig),
                Self::Rsa(_) => self.verify(&Sha1::digest(transcript), sig),
            }
    }
    fn issued(&self, oid: &str, tbs: &[u8], sig: &[u8]) -> bool {
        match (self, oid) {
            (Self::Ec(k), "1.2.840.10045.4.3.2") => Signature::from_der(sig)
                .ok()
                .or_else(|| legacy_signature(sig))
                .is_some_and(|s| k.verify_prehash(&Sha256::digest(tbs), &s).is_ok()),
            (Self::Rsa(k), "1.2.840.113549.1.1.5") => k
                .verify(Pkcs1v15Sign::new::<Sha1>(), &Sha1::digest(tbs), sig)
                .is_ok(),
            (Self::Rsa(k), "1.2.840.113549.1.1.11") => k
                .verify(Pkcs1v15Sign::new::<Sha256>(), &Sha256::digest(tbs), sig)
                .is_ok(),
            _ => false,
        }
    }
}
// HyperCar Mfi3CertificateEncoding. Normalize only missing sign padding in
// the issuer's signature. The original signed TBSCertificate is never edited.
fn legacy_signature(b: &[u8]) -> Option<Signature> {
    if !(8..=72).contains(&b.len()) || b[0] != 48 || b[1] as usize != b.len() - 2 {
        return None;
    }
    let mut rest = &b[2..];
    let mut raw = [0; 64];
    let mut corrected = false;
    for scalar in raw.chunks_exact_mut(32) {
        if *rest.first()? != 2 {
            return None;
        }
        let n = *rest.get(1)? as usize;
        if !(1..=33).contains(&n) {
            return None;
        }
        let mut v = rest.get(2..2 + n)?;
        rest = &rest[2 + n..];
        if v[0] == 0 {
            if n == 1 || v[1] < 128 {
                return None;
            }
            v = &v[1..]
        } else if v[0] >= 128 {
            corrected = true
        }
        if v.len() > 32 {
            return None;
        }
        scalar[32 - v.len()..].copy_from_slice(v)
    }
    if !corrected || !rest.is_empty() {
        return None;
    }
    Signature::from_slice(&raw).ok()
}
fn valid_capabilities(b: &[u8]) -> bool {
    if b.len() != 34 {
        return false;
    }
    if b[0] == 4 {
        return b[1] == 32;
    }
    if b[32..] != [0, 0] {
        return false;
    }
    let mut i = 1;
    if b[0] & 31 == 31 {
        if b[i] == 128 {
            return false;
        }
        let mut tag = 0u64;
        loop {
            if i >= 33 || tag >> 54 != 0 {
                return false;
            }
            let byte = b[i];
            i += 1;
            tag = (tag << 7) | u64::from(byte & 127);
            if byte < 128 {
                break;
            }
        }
        if tag < 31 {
            return false;
        }
    }
    (b[i] as usize) < b.len() - i
}
fn leaf(bytes: &[u8]) -> Option<Certificate> {
    if let Ok(c) = Certificate::from_der(bytes) {
        return Some(c);
    }
    let info = ContentInfo::from_der(bytes).ok()?;
    if info.content_type.to_string() != "1.2.840.113549.1.7.2" {
        return None;
    }
    let signed = info.content.decode_as::<SignedData>().ok()?;
    let set = signed.certificates?.0;
    if set.len() > 8 {
        return None;
    }
    let mut result = None;
    for choice in set.iter() {
        let CertificateChoices::Certificate(c) = choice else {
            return None;
        };
        if !c
            .tbs_certificate
            .get::<BasicConstraints>()
            .ok()?
            .is_some_and(|(_, b)| b.ca)
            && result.replace(c.clone()).is_some()
        {
            return None;
        }
    }
    result
}
pub fn verify(bytes: &[u8]) -> Option<Key> {
    if bytes.is_empty() || bytes.len() > 65535 {
        return None;
    }
    let c = leaf(bytes)?;
    let t = &c.tbs_certificate;
    if t.signature != c.signature_algorithm
        || !t.subject.to_string().starts_with("CN=IPA_")
        || t.validity.not_before.to_unix_duration().as_secs() < 1149033600
        || t.validity.not_after.to_unix_duration() < t.validity.not_before.to_unix_duration()
        || t.get::<BasicConstraints>().ok()?.is_some_and(|(_, v)| v.ca)
        || t.get::<KeyUsage>()
            .ok()?
            .is_some_and(|(_, v)| !v.digital_signature() || v.key_cert_sign())
    {
        return None;
    }
    let key = Key::parse(&c)?;
    let ec = matches!(key, Key::Ec(_));
    if ec {
        let now = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .ok()?;
        if now < t.validity.not_before.to_unix_duration()
            || now > t.validity.not_after.to_unix_duration()
        {
            return None;
        }
    }
    let mut seen = HashSet::new();
    let mut capabilities = false;
    for e in t.extensions.iter().flatten() {
        if !seen.insert(e.extn_id) {
            return None;
        }
        match e.extn_id.to_string().as_str() {
            "2.5.29.19" | "2.5.29.15" => (),
            "1.2.840.113635.100.6.36" if ec => {
                let b = e.extn_value.as_bytes();
                capabilities = valid_capabilities(b);
            }
            _ if e.critical => return None,
            _ => (),
        }
    }
    if ec && !capabilities {
        return None;
    }
    let pem: &[u8] = if ec {
        include_bytes!("../target/hp-trust/mfi3-accessory-ca.pem")
    } else {
        include_bytes!("../target/hp-trust/mfi2-accessory-ca.pem")
    };
    let body = t.to_der().ok()?;
    let signature = c.signature.as_bytes()?;
    for root in Certificate::load_pem_chain(pem).ok()? {
        if root.tbs_certificate.subject != t.issuer
            || !root
                .tbs_certificate
                .get::<BasicConstraints>()
                .ok()?
                .is_some_and(|(_, b)| b.ca)
        {
            continue;
        }
        if let Some(issuer) = Key::parse(&root) {
            if issuer.issued(&t.signature.oid.to_string(), &body, signature) {
                return Some(key);
            }
        }
    }
    None
}
