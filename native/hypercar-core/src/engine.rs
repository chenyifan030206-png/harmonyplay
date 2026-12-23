//! HarmonyOS controller identity, per-car pins and transport continuity.
use crate::{
    accessory::{BluetoothIo, Negotiation},
    certificate, crypto,
    iap::Protocol,
    runtime::Handoff,
    session::AuthorizedProvider,
};
use sha2::{Digest, Sha256};
use std::{fs, io::Write, os::unix::fs::OpenOptionsExt, path::PathBuf, sync::Mutex};
use zeroize::Zeroizing;
type R<T> = Result<T, String>;
type Pin = (Vec<u8>, [u8; 32]);
extern "C" {
    fn hp_controller(out: *mut u8, enroll: bool) -> bool;
    fn hp_sign(data: *const u8, n: usize, out: *mut u8) -> bool;
}
fn sign(public: &[u8; 32], data: &[u8]) -> R<[u8; 64]> {
    let mut sig = [0; 64];
    if unsafe { hp_sign(data.as_ptr(), data.len(), sig.as_mut_ptr()) }
        && crypto::ed25519_verify(public, data, &sig)
    {
        Ok(sig)
    } else {
        Err("HUKS".into())
    }
}
fn hex(b: &[u8]) -> String {
    b.iter().map(|v| format!("{v:02X}")).collect()
}
fn mac(s: &str) -> bool {
    let b: Vec<_> = s
        .split(':')
        .filter(|v| v.len() == 2 && v.bytes().all(|x| x.is_ascii_hexdigit()))
        .collect();
    s.len() == 17
        && b.len() == 6
        && u8::from_str_radix(b[0], 16).is_ok_and(|x| x & 1 == 0)
        && !matches!(s, "02:00:00:00:00:00" | "00:00:00:00:00:00")
}
struct Provider {
    g: u32,
    controller: String,
    public: [u8; 32],
    code: Mutex<Zeroizing<Vec<u8>>>,
    accessory: [u8; 32],
    evidence: std::sync::Arc<Mutex<crate::runtime::Evidence>>,
    path: PathBuf,
    prefix: Sha256,
    scope: std::sync::OnceLock<[u8; 32]>,
    saved: std::sync::OnceLock<Option<Pin>>,
    pending: Mutex<Option<Pin>>,
    committed: std::sync::atomic::AtomicBool,
    wifi: Mutex<Protocol>,
}
impl Provider {
    fn read_pin(&self) -> R<Option<Pin>> {
        let b = match fs::read(&self.path) {
            Ok(b) => b,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
            _ => return Err("binding read".into()),
        };
        if !(129..=384).contains(&b.len()) {
            return Err("binding size".into());
        }
        let (data, sig) = b.split_at(b.len() - 64);
        if data[..32] != *self.scope.get().ok_or("binding verification")?
            || !crypto::ed25519_verify(&self.public, data, sig.try_into().unwrap())
        {
            return Err("binding verification".into());
        }
        Ok(Some((
            data[64..].to_vec(),
            data[32..64].try_into().unwrap(),
        )))
    }
    fn commit(&self) -> R<()> {
        let mut pending = self.pending.lock().unwrap();
        if let Some((id, key)) = pending.as_ref() {
            if self.saved.get().ok_or("binding verification")?.is_none() {
                let mut b = self.scope.get().ok_or("binding verification")?.to_vec();
                b.extend(key);
                b.extend(id);
                b.extend(sign(&self.public, &b)?);
                let tmp = self.path.with_extension("pending");
                let mut f = fs::OpenOptions::new()
                    .write(true)
                    .create(true)
                    .truncate(true)
                    .mode(0o600)
                    .custom_flags(libc::O_NOFOLLOW)
                    .open(&tmp)
                    .map_err(|_| "pin file")?;
                f.write_all(&b)
                    .and_then(|_| f.sync_all())
                    .map_err(|_| "pin write")?;
                if self.path.exists() {
                    return Err("pin conflict".into());
                }
                if !self.current(self.g) {
                    let _ = fs::remove_file(tmp);
                    return Err("cancelled".into());
                }
                fs::rename(tmp, &self.path).map_err(|_| "pin commit")?;
            }
            self.committed
                .store(true, std::sync::atomic::Ordering::Release);
            *pending = None
        }
        Ok(())
    }
    fn check(&self, g: u32) -> R<()> {
        if self.current(g) {
            Ok(())
        } else {
            Err("expired".into())
        }
    }
}
impl AuthorizedProvider for Provider {
    fn bind_receiver(&self, id: &str) -> R<()> {
        self.check(self.g)?;
        if id.is_empty() {
            return Err("receiver ID".into());
        }
        let mut hash = self.prefix.clone();
        hash.update(id.as_bytes());
        let scope: [u8; 32] = hash.finalize().into();
        if *self.scope.get_or_init(|| scope) != scope {
            return Err("binding verification".into());
        }
        if self.saved.get().is_some() {
            return Ok(());
        }
        let saved = self.read_pin()?;
        if let Some((_, key)) = &saved {
            self.check_pin(key)?;
            self.code.lock().unwrap().clear();
        } else if self.code.lock().unwrap().is_empty() {
            return Err("pair code required".into());
        }
        self.saved
            .set(saved)
            .map_err(|_| "binding verification".to_string())
    }
    fn current(&self, g: u32) -> bool {
        g != 0 && g == self.g && crate::runtime::live(g)
    }
    fn authorized_identifier(&self) -> R<&[u8]> {
        self.check(self.g)?;
        Ok(self.controller.as_bytes())
    }
    fn public_key(&self) -> [u8; 32] {
        self.public
    }
    fn sign_controller_proof(&self, b: &[u8]) -> R<[u8; 64]> {
        self.check(self.g)?;
        sign(&self.public, b)
    }
    fn receiver(&self) -> Option<Pin> {
        self.saved.get().cloned().flatten()
    }
    fn take_code(&self) -> R<Zeroizing<Vec<u8>>> {
        let code = std::mem::take(&mut *self.code.lock().unwrap());
        if code.is_empty() {
            return Err("pair code required".into());
        }
        Ok(code)
    }
    fn check_pin(&self, k: &[u8; 32]) -> R<()> {
        self.evidence
            .lock()
            .unwrap()
            .merge(None, None, None, Some(*k))
            .map_err(|_| "key mismatch")?;
        if self
            .saved
            .get()
            .and_then(Option::as_ref)
            .is_some_and(|(_, a)| a != k)
        {
            return Err("key mismatch".into());
        }
        Ok(())
    }
    fn confirmed(&self, id: &[u8], key: [u8; 32]) -> R<()> {
        self.check(self.g)?;
        self.check_pin(&key)?;
        *self.pending.lock().unwrap() = Some((id.to_vec(), key));
        Ok(())
    }
    fn verify_mfi_sap(&self, cert: &[u8], transcript: &[u8], signature: &[u8]) -> Option<bool> {
        let k = certificate::verify(cert)?;
        Some(k.fingerprint() == self.accessory && k.sap(transcript, signature))
    }
    fn wifi_epoch(&self) -> u8 {
        self.wifi.lock().unwrap().epoch()
    }
    fn wifi_rx(&self, g: u32, event: bool, reply: Option<u8>, b: &[u8]) -> R<()> {
        self.check(g)?;
        self.wifi.lock().unwrap().ingress(event, reply, b)
    }
    fn take_wifi_event(&self) -> Option<u8> {
        self.wifi.lock().unwrap().events.pop_front()
    }
    fn wifi_tx(&self, g: u32) -> R<Option<Vec<u8>>> {
        self.check(g)?;
        self.wifi.lock().unwrap().tx()
    }
    fn wifi_written(&self, g: u32, b: &[u8]) -> R<()> {
        self.check(g)?;
        self.wifi.lock().unwrap().written(b)
    }
    fn media_authorized(&self, g: u32) -> bool {
        self.current(g)
            && self.wifi.lock().unwrap().ready()
            && self.committed.load(std::sync::atomic::Ordering::Acquire)
    }
    fn screen_setup(&self) -> R<()> {
        self.wifi.lock().unwrap().startup()
    }
    fn persist_verified(&self) -> R<()> {
        self.check(self.g)?;
        let mut wifi = self.wifi.lock().unwrap();
        if wifi.ready() && wifi.drained() {
            wifi.seal();
            drop(wifi);
            self.commit()?
        }
        Ok(())
    }
}
pub fn start(n: Negotiation, io: &BluetoothIo) -> R<()> {
    let g = n.generation;
    if !mac(&n.local) || !n.dir.is_absolute() || !matches!(n.profile.as_str(), "IDC23" | "MGU") {
        return Err("identity".into());
    }
    let path = n.dir.join(format!(
        "hp-{}.pin",
        hex(&Sha256::digest(n.target.as_bytes()))
    ));
    if !path.exists() && n.code.is_empty() {
        return Err("pair code required".into());
    }
    io.trace(17)?;
    let mut public = [0; 32];
    if !unsafe { hp_controller(public.as_mut_ptr(), !path.exists() && !n.code.is_empty()) } {
        return Err("HUKS".into());
    }
    io.trace(18)?;
    let mut raw: [u8; 32] = Sha256::digest(public).into();
    raw[6] = raw[6] & 15 | 0x80;
    raw[8] = raw[8] & 63 | 0x80;
    let h = hex(&raw[..16]);
    let controller = format!(
        "{}-{}-{}-{}-{}",
        &h[..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..]
    );
    let id9 = n.profile == "IDC23";
    let mut bt = Protocol::new(None, n.local.clone(), id9, controller.clone());
    bt.begin(&n.syn, &n.syn_ack)?;
    if n.ack.len() > 9 {
        bt.receive(&n.ack)?
    }
    bt.receive(&n.remainder)?;
    loop {
        if !crate::runtime::live(g) {
            return Err("cancelled".into());
        }
        drain(&mut bt, io)?;
        if bt.ready()
            && bt.drained()
            && (bt.route.id.is_some() || bt.legacy_ready())
            && bt.route.wifi.is_some()
        {
            break;
        }
        let input = io.receive()?;
        if input.is_empty() {
            bt.idle()?;
        } else {
            bt.receive(&input)?;
        }
    }
    let accessory = bt.fingerprint()?;
    let receiver_id = bt.route.id.clone().unwrap_or_default();
    if receiver_id.is_empty() {
        io.trace(19)?
    }
    bt.seal();
    let (ssid, psk, security) = bt.route.wifi.clone().ok_or("network")?;
    let mut hash = Sha256::new();
    hash.update(b"HarmonyPlay.pin.v1");
    hash.update(accessory);
    hash.update(public);
    hash.update(n.local.as_bytes());
    hash.update(n.target.as_bytes());
    hash.update([0]);
    let evidence = std::sync::Arc::new(Mutex::new(crate::runtime::Evidence::default()));
    evidence.lock().unwrap().merge(
        bt.route.id.as_deref(),
        bt.route.peer,
        bt.route.port,
        bt.route.key,
    )?;
    let provider = Provider {
        g,
        public,
        code: Mutex::new(n.code),
        accessory,
        evidence: evidence.clone(),
        path,
        prefix: hash,
        scope: Default::default(),
        saved: Default::default(),
        pending: Mutex::new(None),
        committed: false.into(),
        wifi: Mutex::new(Protocol::new(
            Some(accessory),
            n.local.clone(),
            id9,
            controller.clone(),
        )),
        controller,
    };
    if !receiver_id.is_empty() {
        provider.bind_receiver(&receiver_id)?
    }
    io.publish(Handoff {
        evidence: evidence.clone(),
        generation: g,
        target: n.target,
        profile: n.profile,
        ssid,
        psk,
        security,
        peer: bt.route.peer,
        endpoint: bt.route.port,
        receiver_id,
        sender_id: n.local,
        version: "0.3.4".into(),
        provider: Box::new(provider),
    })?;
    io.trace(20)?;
    while crate::runtime::live(g) {
        let input = io.receive()?;
        if input.is_empty() {
            bt.idle()?
        } else {
            bt.receive(&input)?;
            if let Some(id) = bt.route.id.as_deref() {
                evidence.lock().unwrap().merge(
                    Some(id),
                    bt.route.peer,
                    bt.route.port,
                    bt.route.key,
                )?;
            }
        }
        if let Some(status) = crate::runtime::playback(g) {
            bt.business_update(status)?;
        }
        drain(&mut bt, io)?;
    }
    Ok(())
}
fn drain(bt: &mut Protocol, io: &BluetoothIo) -> R<()> {
    loop {
        let next = bt.tx()?;
        while let Some(event) = bt.events.pop_front() {
            io.trace(event)?
        }
        let Some(data) = next else { return Ok(()) };
        let replay = bt.replaying();
        io.send(data.clone())?;
        bt.written(&data)?;
        // Give an already queued acknowledgement precedence over another timeout.
        if replay {
            return Ok(());
        }
    }
}
