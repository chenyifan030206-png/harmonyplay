//! Controller-side resource arbitration, matching CatPlay's initial modes and request semantics.
use crate::bplist::Value;

const ANYTIME: i64 = 100;
const USER_INITIATED: i64 = 500;
const NEVER: i64 = 1000;

#[derive(Clone, Debug, PartialEq, Eq)]
enum BorrowId {
    Anonymous,
    Number(i64),
    Text(String),
    // Keep /info ownership intact on malformed input. Only a formal release can clear it.
    UnknownInitial,
}
impl BorrowId {
    fn parse(value: &Value) -> Option<Self> {
        match value.get("borrowID") {
            None => Some(Self::Anonymous),
            Some(Value::Int(n)) => Some(Self::Number(*n)),
            Some(Value::String(s)) if s.len() <= 256 => Some(Self::Text(s.clone())),
            _ => None, // A malformed release must never pop an anonymous borrow.
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Borrow {
    id: BorrowId,
    unborrow: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Resource {
    permanent: i64,
    current: i64,
    borrows: Vec<Borrow>,
    take: i64,
    borrow: i64,
}

// Track which resource fields came from /info. Two declarations can supply
// complementary constraints without letting a default overwrite an explicit one.
#[derive(Default)]
struct ResourceFields {
    current: bool,
    permanent: bool,
    take: bool,
    borrow: bool,
    unborrow: bool,
}
impl ResourceFields {
    fn merge_owner(&mut self, resource: &mut Resource, entry: &Value) -> Option<()> {
        let fields = entry.as_dict()?;
        for key in [
            "resourceID",
            "permanentEntity",
            "entity",
            "takeConstraint",
            "borrowConstraint",
        ] {
            if fields
                .iter()
                .filter(|(k, _)| k.as_str() == Some(key))
                .nth(1)
                .is_some()
            {
                return None;
            }
        }
        let owner = integer(entry, "permanentEntity")?;
        if !(1..=2).contains(&owner) || self.permanent && resource.permanent != owner {
            return None;
        }
        resource.permanent = owner;
        resource.current = owner;
        self.current = true;
        self.permanent = true;
        for (key, seen, field) in [
            ("takeConstraint", &mut self.take, &mut resource.take),
            ("borrowConstraint", &mut self.borrow, &mut resource.borrow),
        ] {
            if entry.get(key).is_none() {
                continue;
            }
            let value = constraint(entry, key)?;
            if *seen && *field != value {
                return None;
            }
            *field = value;
            *seen = true;
        }
        Some(())
    }

    fn ownership(entry: &Value) -> Self {
        Self {
            current: true,
            permanent: true,
            take: entry.get("takeConstraint").is_some(),
            borrow: entry.get("borrowConstraint").is_some(),
            unborrow: false,
        }
    }
}
impl Default for Resource {
    fn default() -> Self {
        Self::owned(1, ANYTIME, ANYTIME)
    }
}
impl Resource {
    fn owned(entity: i64, take: i64, borrow: i64) -> Self {
        Self {
            permanent: entity,
            current: entity,
            borrows: Vec::new(),
            take,
            borrow,
        }
    }
    fn unborrow_constraint(&self) -> i64 {
        self.borrows
            .iter()
            .map(|b| b.unborrow)
            .max()
            .unwrap_or(ANYTIME)
    }
    fn record_borrow(&mut self, id: BorrowId, unborrow: i64) -> bool {
        // Preserve the single anonymous camera borrow on a receiver-owned screen.
        // Otherwise only named borrows are idempotent; anonymous borrows nest.
        if id != BorrowId::Anonymous || self.permanent == self.current {
            if let Some(existing) = self.borrows.iter_mut().find(|b| b.id == id) {
                // A retransmitted ID can tighten the constraint, never silently relax it.
                existing.unborrow = if id == BorrowId::Anonymous {
                    unborrow
                } else {
                    existing.unborrow.max(unborrow)
                };
                return true;
            }
        }
        if self.borrows.len() >= 64 {
            return false;
        }
        self.borrows.push(Borrow { id, unborrow });
        true
    }
    fn allowed(priority: i64, constraint: i64) -> bool {
        match constraint {
            ANYTIME => true,
            USER_INITIATED => priority == USER_INITIATED,
            _ => false,
        }
    }
    fn take_by(&mut self, actor: i64, priority: i64, take: i64, borrow: i64) -> bool {
        let other = 3 - actor;
        if self.current == other && !Self::allowed(priority, self.unborrow_constraint()) {
            return false;
        }
        if self.permanent != actor && !Self::allowed(priority, self.take) {
            return false;
        }
        *self = Self::owned(actor, take, borrow);
        true
    }
    fn request(&mut self, value: &Value, actor: i64) -> bool {
        let other = 3 - actor;
        match integer(value, "transferType") {
            Some(1) => {
                let (Some(priority), Some(take), Some(borrow)) = (
                    priority(value),
                    constraint(value, "takeConstraint"),
                    constraint(value, "borrowConstraint"),
                ) else {
                    return false;
                };
                self.take_by(actor, priority, take, borrow)
            }
            Some(2) => {
                if !release_fields_empty(value) {
                    return false;
                }
                if self.permanent == actor {
                    *self = Self::owned(0, ANYTIME, ANYTIME);
                } else if self.current == actor && self.permanent == other {
                    // Untake releases all temporary holds without changing the permanent grant.
                    self.borrows.clear();
                    self.current = self.permanent;
                }
                true
            }
            Some(3) => {
                if value.get("takeConstraint").is_some() || value.get("borrowConstraint").is_some()
                {
                    return false;
                }
                let (Some(priority), Some(unborrow)) =
                    (priority(value), constraint(value, "unborrowConstraint"))
                else {
                    return false;
                };
                let Some(id) = BorrowId::parse(value) else {
                    return false;
                };
                if self.permanent == actor {
                    if self.current != actor || resource_id(value) != Some(0) {
                        return false;
                    }
                } else if self.current != actor {
                    if !Self::allowed(priority, self.borrow) {
                        return false;
                    }
                    self.permanent = other;
                    self.current = actor;
                }
                self.record_borrow(id, unborrow)
            }
            Some(4) => {
                if !release_fields_empty(value) {
                    return false;
                }
                let Some(id) = BorrowId::parse(value) else {
                    return false;
                };
                if self.current == actor {
                    if let Some(index) = self.borrows.iter().rposition(|b| b.id == id) {
                        self.borrows.remove(index);
                        if self.borrows.is_empty() {
                            self.current = self.permanent;
                        }
                    }
                } else if self.current == other && self.permanent == actor {
                    return false;
                }
                true
            }
            _ => false,
        }
    }
}

fn integer(v: &Value, key: &str) -> Option<i64> {
    v.get(key).and_then(Value::as_int)
}
fn resource_id(v: &Value) -> Option<usize> {
    match integer(v, "resourceID")? {
        id @ 1..=2 => Some(id as usize - 1),
        _ => None,
    }
}
fn priority(v: &Value) -> Option<i64> {
    integer(v, "transferPriority").filter(|n| matches!(*n, ANYTIME | USER_INITIATED))
}
fn constraint(v: &Value, key: &str) -> Option<i64> {
    integer(v, key).filter(|n| matches!(*n, ANYTIME | USER_INITIATED | NEVER))
}
fn optional_constraint(v: &Value, key: &str) -> Option<i64> {
    if v.get(key).is_none() {
        Some(ANYTIME)
    } else {
        constraint(v, key)
    }
}
fn release_fields_empty(v: &Value) -> bool {
    [
        "transferPriority",
        "takeConstraint",
        "borrowConstraint",
        "unborrowConstraint",
    ]
    .iter()
    .all(|k| v.get(k).is_none())
}

pub struct Modes {
    resources: [Resource; 2],
    audio: bool,
}
impl Modes {
    pub fn initial(params: &Value, audio: bool) -> Option<Self> {
        params.as_dict()?;
        let mut next = Self {
            resources: Default::default(),
            audio,
        };
        let mut fields: [ResourceFields; 2] = Default::default();
        if let Some(values) = params.get("initialPermanentEntity") {
            let entries = values.as_array()?;
            if entries.len() > 2 {
                return None;
            }
            for v in entries {
                let id = resource_id(v)?;
                fields[id].merge_owner(&mut next.resources[id], v)?;
            }
        }
        if let Some(values) = params.get("resources") {
            let entries = values.as_array()?;
            if entries.len() > 8 {
                return None;
            }
            // /info can put permanent owners beside transfers. Establish all
            // bases first so a later snapshot cannot clear an earlier Borrow.
            for v in entries.iter().filter(|v| v.get("transferType").is_none()) {
                let id = resource_id(v)?;
                if ["transferPriority", "unborrowConstraint", "borrowID"]
                    .iter()
                    .any(|key| v.get(key).is_some())
                    || v.get("entity")
                        .is_some_and(|current| current.as_int() != integer(v, "permanentEntity"))
                {
                    return None;
                }
                fields[id].merge_owner(&mut next.resources[id], v)?;
            }
            for v in entries.iter().filter(|v| v.get("transferType").is_some()) {
                let id = resource_id(v)?;
                let r = &mut next.resources[id];
                match integer(v, "transferType")? {
                    1 => {
                        *r = Resource::owned(
                            2,
                            optional_constraint(v, "takeConstraint")?,
                            optional_constraint(v, "borrowConstraint")?,
                        );
                        if id == 0 {
                            fields[0] = ResourceFields::ownership(v);
                        }
                    }
                    3 => {
                        if id == 0 || r.permanent != 2 {
                            r.current = 2;
                            let borrow_id = BorrowId::parse(v).unwrap_or(BorrowId::UnknownInitial);
                            r.record_borrow(
                                borrow_id,
                                optional_constraint(v, "unborrowConstraint")?,
                            );
                            if id == 0 {
                                fields[0].current = true;
                                fields[0].unborrow = v.get("unborrowConstraint").is_some();
                            }
                        }
                    }
                    2 | 4 => {} // Initial releases do not erase initialPermanentEntity.
                    _ => return None,
                }
            }
        }

        // Require explicit /info ownership. Respect receiver constraints for a user-requested take.
        if !fields[0].current || audio && !fields[1].current {
            return None;
        }
        Some(next)
    }
    pub fn matches_owner(&self, id: i64, entity: Option<i64>) -> bool {
        match id {
            1 => entity == Some(self.resources[0].current),
            2 if self.audio => entity == Some(self.resources[1].current),
            _ => true,
        }
    }
    pub fn claim_audio(&mut self) -> Option<()> {
        let r = &mut self.resources[1];
        if self.audio && (!r.borrows.is_empty() || !r.take_by(1, USER_INITIATED, ANYTIME, ANYTIME))
        {
            return None;
        }
        Some(())
    }
    pub fn claim(&mut self) -> Option<()> {
        let mut next = self.resources.clone();
        for r in next.iter_mut().take(if self.audio { 2 } else { 1 }) {
            if !r.borrows.is_empty() || !r.take_by(1, USER_INITIATED, ANYTIME, ANYTIME) {
                return None;
            }
        }
        self.resources = next;
        Some(())
    }
    pub fn owned(&self) -> bool {
        self.resources[0].current == 1 && (!self.audio || self.resources[1].current == 1)
    }
    pub fn change(&mut self, p: &Value) -> bool {
        let Some(rows) = p.get("resources").and_then(Value::as_array) else {
            return false;
        };
        if rows.is_empty() || rows.len() > 8 || p.get("appStates").is_some() {
            return false;
        }
        let mut next = self.resources.clone();
        for row in rows {
            let Some(i) = resource_id(row) else {
                return false;
            };
            if !next[i].request(row, 2) {
                return false;
            }
        }
        self.resources = next;
        true
    }
    pub fn declaration(&self) -> Value {
        let rows = self
            .resources
            .iter()
            .enumerate()
            .take(if self.audio { 2 } else { 1 })
            .map(|(i, r)| {
                Value::dict(vec![
                    ("resourceID", Value::int(i as i64 + 1)),
                    ("entity", Value::int(r.current)),
                    ("permanentEntity", Value::int(r.permanent)),
                ])
            })
            .collect();
        Value::dict(vec![
            ("type", Value::str("modesChanged")),
            (
                "params",
                Value::dict(vec![("resources", Value::array(rows))]),
            ),
        ])
    }
}
