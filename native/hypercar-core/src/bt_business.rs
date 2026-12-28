//! Foreground Bluetooth subscriptions, adapted from HyperCar Iap2SenderSession,
//! Iap2EaSessions and Iap2NowPlaying. No Android media, contacts or location access.
use super::{fields, get, param, text, word, R};

#[derive(Default)]
pub(super) struct Business {
    ea: Vec<(u8, u16, bool)>,
    next: u16,
    status_allowed: bool,
    subscribed: bool,
    reported: Option<u8>,
    hud_allowed: bool,
    components: Vec<(u16, bool)>,
}
impl Business {
    pub fn identify(&mut self, b: &[u8], id9: bool) -> R<()> {
        let f = fields(b)?;
        let receive = get(&f, 7)?;
        let supports = |id| receive.is_some_and(|v| v.chunks_exact(2).any(|p| word(p) == id));
        self.status_allowed = receive.is_none() || supports(0x5001);
        self.hud_allowed = supports(0x5201);
        if !self.status_allowed {
            self.subscribed = false;
        }
        if !self.hud_allowed {
            self.components.clear();
        }
        let mut next = vec![];
        if !id9 && supports(0xea00) {
            for (_, value) in f.iter().filter(|(id, _)| (10..=12).contains(id)) {
                let Ok(group) = fields(value) else { continue };
                let (Ok(Some([protocol])), Ok(Some(name))) = (get(&group, 0), get(&group, 1))
                else {
                    continue;
                };
                // Never claim an unrelated external accessory protocol.
                if !text(name).is_ok_and(|s| s.eq_ignore_ascii_case("com.bmw.carplay")) {
                    continue;
                }
                let session = self.ea.iter().copied().find(|s| s.0 == *protocol);
                if let Some(s) = session {
                    next.push(s);
                } else {
                    self.next = self.next.checked_add(1).ok_or("session limit")?;
                    next.push((*protocol, self.next, false));
                }
                break;
            }
        }
        self.ea = next;
        Ok(())
    }
    pub fn open(&self) -> Option<Vec<u8>> {
        let (protocol, id, _) = self.ea.iter().find(|s| !s.2)?;
        let mut out = param(0, &[*protocol]);
        out.extend(param(1, &id.to_be_bytes()));
        Some(out)
    }
    pub fn receive(&mut self, id: u16, b: &[u8]) -> Option<u8> {
        let f = fields(b).ok()?;
        match id {
            0xea03 => {
                let id = get(&f, 0).ok()??;
                let status = get(&f, 1).ok()??;
                if id.len() != 2 || !matches!(status, [0] | [1]) {
                    return None;
                }
                let session = self.ea.iter_mut().find(|s| s.1 == word(id) as u16)?;
                session.2 = status == [0];
                Some(if session.2 { 27 } else { 28 })
            }
            0x5000 => {
                if !self.status_allowed {
                    return None;
                }
                let mut wants = b.is_empty();
                for (group, value) in &f {
                    if get(&f, *group).is_err() {
                        return None;
                    }
                    let sub = fields(value).ok()?;
                    if *group == 1 && get(&sub, 0).ok()?.is_some() {
                        wants = true
                    }
                }
                if self.subscribed == wants {
                    return None;
                }
                self.subscribed = wants;
                self.reported = None;
                Some(if wants { 29 } else { 30 })
            }
            0x5002 => {
                self.subscribed = false;
                self.reported = None;
                Some(30)
            }
            0x5200 | 0x5203 if self.hud_allowed => {
                if id == 0x5203 && b.is_empty() {
                    self.components.clear();
                    return Some(32);
                }
                let support = f.iter().any(|(k, v)| *k == 2 && v.is_empty());
                let ids: Vec<_> = f.iter().filter(|(k, _)| *k == 0).map(|(_, v)| *v).collect();
                if ids.is_empty() || ids.iter().any(|v| v.len() != 2) {
                    return None;
                }
                for v in ids {
                    let component = word(v) as u16;
                    self.components.retain(|s| s.0 != component);
                    if id == 0x5200 && self.components.len() < 8 {
                        self.components.push((component, support))
                    }
                }
                Some(if id == 0x5200 { 31 } else { 32 })
            }
            _ => None,
        }
    }
    pub fn update(&mut self, status: u8) -> Option<(u16, Vec<u8>)> {
        if self.subscribed && status <= 2 && self.reported != Some(status) {
            self.reported = Some(status);
            return Some((0x5001, param(1, &param(0, &[status]))));
        }
        // Petal Maps runs outside the foreground session. No native HUD feed
        // is available. Explicitly report inactive rather than invent directions.
        let (component, support) = self.components.pop()?;
        let mut b = param(0, &component.to_be_bytes());
        b.extend(param(1, &[0]));
        b.extend(param(0x0e, &[0, 0]));
        if support {
            b.extend(param(0x14, &[0]));
        }
        Some((0x5201, b))
    }
}
