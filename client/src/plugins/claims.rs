//! Authority is independent of visibility. A dependency never grants authority.
//! A stack is allowed only when every participant opted in to that operation.
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Mode {
    Exclusive,
    Stackable,
}

#[derive(Clone, Deserialize)]
#[serde(untagged)]
pub(super) enum Declaration {
    Names(Vec<String>),
    Modes(#[serde(deserialize_with = "super::dependencies::unique")] BTreeMap<String, Mode>),
}

#[derive(Clone, Copy)]
pub(crate) struct Claimant<'a> {
    pub id: &'a str,
    pub stackable: bool,
    pub dependencies: &'a [String],
    pub incompatible: &'a [String],
    pub incumbent: bool,
}

/// A plugin and the ones it was handed to call.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Lead {
    pub id: String,
    pub next: Vec<Lead>,
}
impl Lead {
    /// Front first.
    pub fn ids(&self) -> Vec<&str> {
        std::iter::once(self.id.as_str())
            .chain(self.next.iter().flat_map(Self::ids))
            .collect()
    }

    /// Who takes over when the one before does not handle something. A plugin
    /// with several behind it has to decide between them itself.
    pub fn chain(&self) -> Vec<String> {
        let mut lead = self;
        let mut out = vec![lead.id.clone()];
        while let [next] = lead.next.as_slice() {
            out.push(next.id.clone());
            lead = next;
        }
        out
    }
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Settled {
    pub lead: Option<Lead>,
    /// The claim has no unambiguous owner and the user has not picked. Only the
    /// incumbent runs meanwhile, if there is one.
    pub clash: bool,
}

/// One question for the user, or one they have answered.
#[derive(Serialize)]
pub(crate) struct Choice {
    pub claim: String,
    pub title: String,
    pub options: Vec<Choices>,
    /// What runs now, front first.
    pub active: Vec<String>,
    pub needed: bool,
}
#[derive(Serialize)]
pub(crate) struct Choices {
    pub id: String,
    /// What would run after picking this one, front first.
    pub runs: Vec<String>,
}

/// Build the host's operation chain from the inside out. Dependencies
/// precede consumers at initialization. Stable IDs break independent ties.
/// This continuation does not confer access to a peer's public API.
fn stack(who: &[Claimant<'_>]) -> Option<Lead> {
    // An optional dependency may be absent, but a present, incompatible
    // version must never be offered as the wrapper's continuation.
    if who.len() > 1
        && who.iter().any(|c| {
            !c.stackable
                || c.incompatible
                    .iter()
                    .any(|id| who.iter().any(|peer| id == peer.id))
        })
    {
        return None;
    }
    let mut remaining = who.to_vec();
    let mut tail = None;
    while !remaining.is_empty() {
        let last = *remaining
            .iter()
            .filter(|c| {
                !remaining
                    .iter()
                    .any(|other| c.dependencies.iter().any(|d| d == other.id))
            })
            .min_by_key(|c| c.id)?;
        remaining.retain(|c| c.id != last.id);
        tail = Some(Lead {
            id: last.id.to_owned(),
            next: tail.into_iter().collect(),
        });
    }
    tail
}

pub(crate) fn settle(who: &[Claimant<'_>], pick: Option<&str>) -> Settled {
    if let Some(lead) = stack(who) {
        return Settled {
            lead: Some(lead),
            clash: false,
        };
    }
    let selected = who.iter().find(|c| Some(c.id) == pick);
    let active = selected.or_else(|| who.iter().find(|c| c.incumbent));
    Settled {
        lead: active.map(|c| Lead {
            id: c.id.into(),
            next: vec![],
        }),
        clash: selected.is_none() && !who.is_empty(),
    }
}

/// None if the plugins settled it among themselves.
pub(crate) fn choice(
    claim: &str,
    claimants: &[Claimant<'_>],
    pick: Option<&str>,
) -> Option<Choice> {
    if !settle(claimants, None).clash {
        return None;
    }
    let runs = |s: Settled| {
        s.lead
            .map(|l| l.ids().into_iter().map(String::from).collect())
            .unwrap_or_default()
    };
    let mut options: Vec<_> = claimants
        .iter()
        .filter_map(|c| {
            let s = settle(claimants, Some(c.id));
            (!s.clash).then(|| Choices {
                id: c.id.into(),
                runs: runs(s),
            })
        })
        .collect();
    options.sort_by(|a, b| a.id.cmp(&b.id));
    let now = settle(claimants, pick);
    Some(Choice {
        claim: claim.into(),
        title: super::packaged::title(claim),
        options,
        needed: now.clash,
        active: runs(now),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_mutually_stackable_operations_can_chain() {
        let a = Claimant {
            id: "a",
            stackable: true,
            dependencies: &[],
            incompatible: &[],
            incumbent: true,
        };
        let b = Claimant {
            id: "b",
            dependencies: &["a".into()],
            incumbent: false,
            ..a
        };
        let c = Claimant {
            id: "c",
            dependencies: &["b".into()],
            ..b
        };
        for list in [
            [a, b, c],
            [b, c, a],
            [c, b, a],
            [a, c, b],
            [c, a, b],
            [b, a, c],
        ] {
            assert_eq!(settle(&list, None).lead.unwrap().chain(), ["c", "b", "a"]);
        }
        let protected = Claimant {
            stackable: false,
            ..a
        };
        let result = settle(&[b, protected], None);
        assert!(result.clash);
        assert_eq!(result.lead.unwrap().chain(), ["a"]);
        assert_eq!(
            settle(&[b, protected], Some("b")).lead.unwrap().chain(),
            ["b"]
        );
        let independent = Claimant {
            dependencies: &[],
            ..c
        };
        assert_eq!(
            settle(&[independent, a], None).lead.unwrap().chain(),
            ["c", "a"]
        );
        assert_eq!(
            settle(&[a, independent], None).lead.unwrap().chain(),
            ["c", "a"]
        );
    }
}
