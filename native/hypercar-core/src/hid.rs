//! AirPlay HID controls, scoped to the device, application collection and report ID.
use crate::bplist::Value;
use std::collections::{BTreeMap, BTreeSet, HashMap};

#[derive(Clone, Default)]
struct Globals {
    page: u32,
    size: usize,
    count: usize,
    id: u8,
    min: i32,
    max: Option<i64>,
}
struct Field {
    id: u8,
    offset: usize,
    size: usize,
    count: usize,
    variable: bool,
    relative: bool,
    controller: bool,
    min: i32,
    usages: Vec<u32>,
}
#[derive(Default)]
struct Device {
    fields: Vec<Field>,
    has_ids: bool,
    touch_reports: BTreeSet<u8>,
    touch_fields: BTreeMap<(u8, usize), TouchFields>,
    touch_pads: BTreeMap<u8, TouchPad>,
    report_bits: HashMap<u8, usize>,
    touch_down: HashMap<u8, u32>,
    call_control_reports: BTreeMap<u8, CallControlReport>,
    pressed: HashMap<u8, BTreeSet<u32>>,
}

#[derive(Default)]
struct CallControlReport {
    telephony: bool,
    console: bool,
    other_input: bool,
    input_items: usize,
}

#[derive(Clone, Copy)]
struct TouchField {
    offset: usize,
    size: usize,
    min: i64,
    max: Option<i64>,
}

impl TouchField {
    fn read(self, bytes: &[u8]) -> i64 {
        let value = read_bits(bytes, self.offset, self.size);
        if self.min >= 0 {
            return i64::from(value);
        }
        let shift = 32 - self.size;
        i64::from(((value << shift) as i32) >> shift)
    }

    fn pixel(self, bytes: &[u8], extent: u32, max: i64) -> u32 {
        let value = self.read(bytes).clamp(self.min, max) - self.min;
        let range = max - self.min;
        let last_pixel = extent.saturating_sub(1);
        if self.min == 0 && range == i64::from(extent) {
            return (value as u32).min(last_pixel);
        }
        ((value as u64 * u64::from(last_pixel) + (range as u64 / 2)) / range as u64) as u32
    }
}

#[derive(Default)]
struct TouchFields {
    tip: Option<TouchField>,
    touch: Option<TouchField>,
    identifier: Option<TouchField>,
    transducer: Option<TouchField>,
    ambiguous_identifier: bool,
    x: Option<TouchField>,
    y: Option<TouchField>,
    ambiguous: bool,
}

impl TouchFields {
    fn set(&mut self, usage: u32, field: TouchField) {
        let slot = match usage {
            0xd0042 => &mut self.tip,
            0xd0033 => &mut self.touch,
            0xd0038 | 0xd0051 => {
                let id = if usage == 0xd0051 {
                    &mut self.identifier
                } else {
                    &mut self.transducer
                };
                self.ambiguous_identifier |= id.replace(field).is_some();
                return;
            }
            0x10030 => &mut self.x,
            0x10031 => &mut self.y,
            _ => return,
        };
        self.ambiguous |= slot.replace(field).is_some();
    }

    fn sample(&self, bytes: &[u8], display: (u32, u32)) -> Option<TouchSample> {
        let (tip, x, y) = (self.tip.or(self.touch)?, self.x?, self.y?);
        let (max_x, max_y) = (x.max?, y.max?);
        if !(x.min..=max_x).contains(&x.read(bytes))
            || !(y.min..=max_y).contains(&y.read(bytes))
            || self.ambiguous
            || max_x <= x.min
            || max_y <= y.min
        {
            return None;
        }
        Some(TouchSample {
            pressed: tip.read(bytes) != 0,
            x: x.pixel(bytes, display.0, max_x),
            y: y.pixel(bytes, display.1, max_y),
        })
    }
}

// A Touch Pad uses its own coordinate system. Only accept an unambiguous
// absolute contact and measure motion relative to the declared axis ranges.
#[derive(Default)]
struct TouchPad {
    fields: TouchFields,
    grant: (u64, u64),
    origin: Option<(i64, i64)>,
    dispatched: bool,
}

impl TouchPad {
    fn contact(&self, body: &[u8]) -> Option<(bool, i64, i64)> {
        if self.fields.ambiguous {
            return None;
        }
        let down = self.fields.tip.or(self.fields.touch)?.read(body);
        if !matches!(down, 0 | 1) {
            return None;
        }
        let axis = |field: TouchField| {
            let max = field.max?;
            let v = field.read(body);
            if max <= field.min || !(field.min..=max).contains(&v) {
                return None;
            }
            // Normalize to the MBUX pad's 0..340 range, independent of video geometry.
            Some((v - field.min) * 340 / (max - field.min))
        };
        Some((down == 1, axis(self.fields.x?)?, axis(self.fields.y?)?))
    }

    fn swipe(&mut self, body: Option<&[u8]>, grant: (u64, u64)) -> Option<u32> {
        if self.grant != grant {
            self.origin = None;
            self.grant = grant;
        }
        let Some((down, x, y)) = body.and_then(|b| self.contact(b)) else {
            self.origin = None;
            return None;
        };
        let Some((x0, y0)) = self.origin else {
            self.origin = down.then_some((x, y));
            self.dispatched = false;
            return None;
        };
        // Some receivers only send the origin and the final position on lift.
        if !down {
            self.origin = None;
        }
        let (dx, dy) = (x - x0, y - y0);
        if self.dispatched || dx.abs().max(dy.abs()) < 40 {
            return None;
        }
        self.dispatched = true;
        Some(if dx.abs() > dy.abs() {
            if dx < 0 {
                CONSOLE_LEFT
            } else {
                CONSOLE_RIGHT
            }
        } else if dy < 0 {
            CONSOLE_UP
        } else {
            CONSOLE_DOWN
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct TouchSample {
    pub pressed: bool,
    pub x: u32,
    pub y: u32,
}
pub const CONSOLE_BACK: u32 = 0x30001;
pub const CONSOLE_SELECT: u32 = 0x30002;
pub const CONSOLE_LEFT: u32 = 0x30003;
pub const CONSOLE_RIGHT: u32 = 0x30004;
pub const CONSOLE_UP: u32 = 0x30005;
pub const CONSOLE_DOWN: u32 = 0x30006;
pub const CONSOLE_PREV: u32 = 0x30007;
pub const CONSOLE_NEXT: u32 = 0x30008;

// Keep the Telephony page: its digit usages overlap Consumer media keys.
pub const PHONE_HOOK: u32 = 0x000b_0020;
pub const PHONE_DROP: u32 = 0x000b_0026;
pub fn is_phone_key(key: u32) -> bool {
    matches!(key, PHONE_HOOK | PHONE_DROP)
}

const MULTI_AXIS_CONTROLLER: u32 = 0x0001_0008;
const TOUCH_PAD: u32 = 0x000d_0005;
const MAX_ROTATION_STEPS: usize = 16;

fn supported(u: u32) -> bool {
    matches!(
        u,
        0xb0 | 0xb1 | 0xb3 | 0xb4 | 0xb5 | 0xb6 | 0xb7 | 0xb9 | 0xcd | 0xcf
    )
}

pub(crate) const MAX_HID_DEVICES: usize = 32;

pub(crate) fn device_lists(info: &Value) -> impl Iterator<Item = &[Value]> {
    ["hidDevices", "hids", "hid"]
        .into_iter()
        .filter_map(move |key| info.get(key)?.as_array())
        .map(|devices| &devices[..devices.len().min(MAX_HID_DEVICES)])
}

pub(crate) fn display_bindings(entry: &Value) -> impl Iterator<Item = &Value> {
    entry
        .as_dict()
        .into_iter()
        .flatten()
        .filter_map(|(key, value)| (key.as_str() == Some("displayUUID")).then_some(value))
}

pub(crate) fn identity(v: &Value) -> Option<String> {
    v.as_str()
        .map(|s| {
            s.trim()
                .to_ascii_lowercase()
                .trim_start_matches("0x")
                .to_string()
        })
        .or_else(|| v.as_int().filter(|n| *n >= 0).map(|n| format!("{n:x}")))
}

fn qualified(v: u32, page: u32) -> u32 {
    if v > 0xffff {
        v
    } else {
        (page << 16) | v
    }
}
fn read_bits(bytes: &[u8], offset: usize, size: usize) -> u32 {
    (0..size).fold(0, |value, i| {
        let bit = offset + i;
        value | (u32::from((bytes[bit / 8] >> (bit % 8)) & 1) << i)
    })
}

impl Device {
    fn parse(bytes: &[u8]) -> Option<Self> {
        Self::parse_with_outback(bytes, false)
    }

    fn parse_with_outback(bytes: &[u8], outback: bool) -> Option<Self> {
        if bytes.len() > 4096 {
            return None;
        }
        let (mut at, mut g, mut stack) = (0, Globals::default(), Vec::new());
        let (mut usages, mut range) = (Vec::new(), None);
        let mut device = Self::default();
        let (mut application, mut finger, mut next_finger) = (0, 0, 0);
        let mut collections = Vec::new();
        while at < bytes.len() {
            let prefix = bytes[at];
            at += 1;
            if prefix == 0xfe {
                let len = *bytes.get(at)? as usize;
                at = at.checked_add(2 + len)?;
                if at > bytes.len() {
                    return None;
                }
                continue;
            }
            let size = match prefix & 3 {
                3 => 4,
                n => n as usize,
            };
            let data = bytes.get(at..at + size)?;
            at += size;
            let value = data
                .iter()
                .enumerate()
                .fold(0u32, |v, (i, b)| v | ((*b as u32) << (8 * i)));
            let signed = || match size {
                1 => value as i8 as i32,
                2 => value as i16 as i32,
                _ => value as i32,
            };
            match ((prefix >> 2) & 3, prefix >> 4) {
                (1, 0) => g.page = value,
                (1, 1) => g.min = signed(),
                (1, 2) => {
                    g.max = Some(if g.min < 0 {
                        i64::from(signed())
                    } else {
                        i64::from(value)
                    })
                }
                (1, 7) => g.size = value as usize,
                (1, 8) => {
                    if value == 0 || value > 255 {
                        return None;
                    }
                    g.id = value as u8;
                    device.has_ids = true;
                }
                (1, 9) => g.count = value as usize,
                (1, 10) => {
                    if stack.len() > 16 {
                        return None;
                    }
                    stack.push(g.clone());
                }
                (1, 11) => g = stack.pop()?,
                (2, 0) => usages.push(qualified(value, g.page)),
                (2, 1) => range = Some(qualified(value, g.page)),
                (2, 2) => {
                    let start = range.take()?;
                    let end = qualified(value, g.page);
                    if end < start || end - start > 512 {
                        return None;
                    }
                    usages.extend(start..=end);
                }
                (0, 10) => {
                    collections.push((application, finger));
                    if value == 1 {
                        application = usages.first().copied().unwrap_or(0);
                        finger = 0;
                    }
                    if usages.first() == Some(&0xd0022) {
                        next_finger += 1;
                        finger = next_finger;
                    }
                    usages.clear();
                    range = None;
                }
                (0, 12) => {
                    (application, finger) = collections.pop()?;
                    usages.clear();
                    range = None;
                }
                (0, 8) => {
                    if g.size == 0 || g.size > 32 || g.count > 256 {
                        return None;
                    }
                    let offset = *device.report_bits.get(&g.id).unwrap_or(&0);
                    let end = offset.checked_add(g.size.checked_mul(g.count)?)?;
                    if end > 32768 {
                        return None;
                    }
                    device.report_bits.insert(g.id, end);
                    let controller = application == MULTI_AXIS_CONTROLLER;
                    if value & 1 == 0 {
                        let report = device.call_control_reports.entry(g.id).or_default();
                        report.input_items += 1;
                        report.telephony |= application >> 16 == 0x0b
                            || usages.iter().any(|usage| usage >> 16 == 0x0b);
                        report.console |= controller;
                        report.other_input |= usages.is_empty()
                            || !usages.iter().all(|&usage| {
                                is_phone_key(usage)
                                    || usage == 0xb0000
                                    || usage == 0xc0224
                                    || (usage >> 16 == 0x0c && supported(usage & 0xffff))
                                    || (controller
                                        && (usage >> 16 == 0x09
                                            || matches!(usage, 0x10030 | 0x10031 | 0x10038)))
                            });
                    }
                    let digitizer = application >> 16 == 0x0d;
                    if digitizer {
                        device.touch_reports.insert(g.id);
                    }
                    if application == TOUCH_PAD {
                        device.touch_pads.entry(g.id).or_default();
                    }
                    if (matches!(application, 0xd0004 | TOUCH_PAD)
                        || outback && (digitizer || application >> 16 == 1))
                        && value & 7 == 2
                    {
                        for (index, &usage) in usages.iter().take(g.count).enumerate() {
                            if matches!(
                                usage,
                                0xd0042 | 0xd0033 | 0xd0038 | 0xd0051 | 0x10030 | 0x10031
                            ) {
                                let fields = if application == TOUCH_PAD {
                                    &mut device.touch_pads.entry(g.id).or_default().fields
                                } else {
                                    device.touch_fields.entry((g.id, finger)).or_default()
                                };
                                fields.set(
                                    usage,
                                    TouchField {
                                        offset: offset + index * g.size,
                                        size: g.size,
                                        min: i64::from(g.min),
                                        max: g.max,
                                    },
                                );
                            }
                        }
                    }
                    if !digitizer
                        && value & 1 == 0
                        && usages.iter().any(|u| {
                            matches!(u >> 16, 0x0b | 0x0c)
                                || controller && matches!(u, 0x90001 | 0x10030 | 0x10031 | 0x10038)
                        })
                    {
                        device.fields.push(Field {
                            id: g.id,
                            offset,
                            size: g.size,
                            count: g.count,
                            variable: value & 2 != 0,
                            relative: value & 4 != 0,
                            controller,
                            min: g.min,
                            usages: usages.clone(),
                        });
                    }
                    usages.clear();
                    range = None;
                }
                (0, _) => {
                    usages.clear();
                    range = None;
                }
                _ => {}
            }
        }
        if outback {
            device
                .touch_reports
                .extend(device.touch_fields.iter().filter_map(|(&(id, _), fields)| {
                    (fields.tip.or(fields.touch).is_some()
                        && fields.x.is_some()
                        && fields.y.is_some())
                    .then_some(id)
                }));
            device
                .touch_fields
                .retain(|(id, _), _| device.touch_reports.contains(id));
        }
        (collections.is_empty() && (!device.fields.is_empty() || !device.touch_reports.is_empty()))
            .then_some(device)
    }

    fn report(&mut self, bytes: &[u8]) -> Vec<u32> {
        let (id, body) = if self.has_ids {
            match bytes.split_first() {
                Some((id, b)) => (*id, b),
                None => return vec![],
            }
        } else {
            (0, bytes)
        };
        let Some(&required) = self.report_bits.get(&id) else {
            return vec![];
        };
        if required > body.len() * 8 {
            return vec![];
        }
        let mut down = BTreeSet::new();
        let mut rotation = Vec::new();
        for f in self.fields.iter().filter(|f| f.id == id) {
            for i in 0..f.count {
                let value = read_bits(body, f.offset + i * f.size, f.size);
                let usage = if f.variable {
                    if value == 0 {
                        continue;
                    }
                    f.usages.get(i).or_else(|| f.usages.last()).copied()
                } else {
                    let index = value as i64 - f.min as i64;
                    if index < 0 {
                        continue;
                    }
                    f.usages.get(index as usize).copied()
                };
                let Some(u) = usage else {
                    continue;
                };
                if u >> 16 == 0x0c && supported(u & 0xffff) {
                    down.insert(u & 0xffff);
                } else if is_phone_key(u) {
                    down.insert(u);
                } else if u == 0xc0224 {
                    down.insert(CONSOLE_BACK);
                } else if f.controller && f.variable {
                    // BMW describes its push axes as signed, absolute and centered at zero.
                    // Wheel is a signed relative delta, including successive identical samples.
                    let shift = 32 - f.size;
                    let signed = ((value << shift) as i32) >> shift;
                    match (u, f.relative) {
                        (0x90001, false) => {
                            down.insert(CONSOLE_SELECT);
                        }
                        (0x10030, false) if f.min < 0 => {
                            down.insert(if signed < 0 {
                                CONSOLE_LEFT
                            } else {
                                CONSOLE_RIGHT
                            });
                        }
                        (0x10031, false) if f.min < 0 => {
                            down.insert(if signed < 0 { CONSOLE_UP } else { CONSOLE_DOWN });
                        }
                        (0x10038, true) if f.min < 0 => {
                            let count = (signed.unsigned_abs() as usize)
                                .min(MAX_ROTATION_STEPS - rotation.len());
                            let direction = if signed < 0 {
                                CONSOLE_PREV
                            } else {
                                CONSOLE_NEXT
                            };
                            rotation.resize(rotation.len() + count, direction);
                        }
                        _ => {}
                    }
                }
            }
        }
        let previous = self.pressed.entry(id).or_default();
        let mut edges: Vec<u32> = down.difference(previous).copied().collect();

        edges.extend(rotation);
        *previous = down;
        edges
    }
}
pub(crate) fn display_id(v: &Value) -> Option<String> {
    if let Some(s) = v.as_str() {
        return (!s.trim().is_empty() && s.len() <= 128).then(|| s.to_ascii_lowercase());
    }
    let bytes: [u8; 16] = v.as_bytes()?.try_into().ok()?;
    let hex = format!("{:032x}", u128::from_be_bytes(bytes));
    Some(format!(
        "{}-{}-{}-{}-{}",
        &hex[..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..]
    ))
}

pub struct Controls {
    pub bootstrap: Vec<Value>,
    devices: HashMap<String, Device>,
    size: (u32, u32),
    pub focus: u32,
    last: Option<std::time::Instant>,
}
impl Controls {
    pub fn new(info: &Value, uuid: &str, size: (u32, u32)) -> Self {
        let mut devices = HashMap::new();
        let mut seen = BTreeSet::new();
        let multi = info
            .get("displays")
            .and_then(Value::as_array)
            .is_some_and(|a| a.len() > 1);
        for d in device_lists(info).flatten() {
            let Some(id) = d
                .get("uuid")
                .and_then(identity)
                .filter(|v| !v.is_empty() && v.len() <= 128)
            else {
                continue;
            };
            if !seen.insert(id.clone()) {
                devices.remove(&id);
                continue;
            }
            let bindings: Vec<_> = display_bindings(d).collect();
            if (multi && bindings.is_empty())
                || bindings
                    .iter()
                    .any(|v| !display_id(v).is_some_and(|a| a.eq_ignore_ascii_case(uuid)))
            {
                continue;
            }
            if let Some(device) = d
                .get("hidDescriptor")
                .or_else(|| d.get("reportDescriptor"))
                .and_then(Value::as_bytes)
                .and_then(Device::parse)
            {
                devices.insert(id, device);
            }
        }
        // Echo only wire IDs whose descriptor and unique screen binding
        // survived the entire scan (including later conflicting aliases).
        let bootstrap = device_lists(info)
            .flatten()
            .filter_map(|d| d.get("uuid"))
            .filter(|id| identity(id).is_some_and(|key| devices.contains_key(&key)))
            .take(MAX_HID_DEVICES)
            .cloned()
            .collect();
        Self {
            bootstrap,
            devices,
            size,
            focus: 0,
            last: None,
        }
    }
    pub fn process(&mut self, v: &Value) -> Option<i32> {
        let p = v.get("params").unwrap_or(v);
        let id = p.get("uuid").or_else(|| v.get("uuid")).and_then(identity)?;
        if v.get("uuid")
            .is_some_and(|a| identity(a).as_ref() != Some(&id))
        {
            return None;
        }
        let d = self.devices.get_mut(&id)?;
        let bytes = match (p.get("report"), v.get("hidReport")) {
            (Some(b), None) | (None, Some(b)) => b.as_bytes()?,
            _ => return None,
        };
        let (rid, body) = if d.has_ids {
            let (i, b) = bytes.split_first()?;
            (*i, b)
        } else {
            (0, bytes)
        };
        if body.len() != d.report_bits.get(&rid)?.div_ceil(8) {
            return None;
        }
        let mut action = 0;
        if let Some(pad) = d.touch_pads.get_mut(&rid) {
            if let Some(key) = pad.swipe(Some(body), (1, 1)) {
                self.focus = matches!(key, CONSOLE_RIGHT | CONSOLE_DOWN) as u32
            }
        } else if d.touch_reports.contains(&rid) {
            let old = d.touch_down.remove(&rid);
            let mut fields = d.touch_fields.iter().filter(|((i, _), _)| *i == rid);
            let sample = fields.next()?.1.sample(body, self.size)?;
            if fields.next().is_some() {
                return None;
            }
            let x = sample.x * 100 / self.size.0;
            let y = sample.y * 100 / self.size.1;
            if !(35..90).contains(&y) {
                return None;
            }
            let hit = match x {
                5..=46 => 0,
                53..=94 => 1,
                _ => return None,
            };
            if sample.pressed {
                if old.is_none() || old == Some(hit) {
                    d.touch_down.insert(rid, hit);
                    self.focus = hit
                }
            } else if old == Some(hit) {
                action = 100 + hit as i32
            }
        } else {
            for key in d.report(bytes) {
                match key {
                    CONSOLE_LEFT | CONSOLE_UP | CONSOLE_PREV => self.focus = 0,
                    CONSOLE_RIGHT | CONSOLE_DOWN | CONSOLE_NEXT => self.focus = 1,
                    CONSOLE_SELECT => action = 100 + self.focus as i32,
                    0xcd => action = 100,
                    0xb7 => action = 101,
                    0xb0 => action = 102,
                    0xb1 => action = 103,
                    _ => (),
                }
            }
        }
        if action != 0 && self.last.is_none_or(|t| t.elapsed().as_millis() >= 180) {
            self.last = Some(std::time::Instant::now());
            Some(action)
        } else {
            Some(0)
        }
    }
}
