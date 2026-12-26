//! Resolve the package without loading executable code. A source must identify
//! exactly one binding, even if two versions happen to match the same range.
use super::*;
use dependencies::Status;
use serde::Serialize;

#[derive(Clone)]
pub(crate) struct Import {
    pub path: PathBuf,
    pub source: String,
    pub version: String,
    pub provides: BTreeMap<String, String>,
}

#[derive(Default, Clone)]
pub(super) struct Resolution {
    pub disabled: bool,
    pub problem: Option<String>,
    pub ids: Vec<String>,
    pub incompatible: Vec<String>,
    pub imports: Vec<Import>,
    pub yielded: BTreeMap<String, String>,
    status: Vec<Status>,
}
impl Resolution {
    pub fn available(&self) -> bool {
        !self.disabled && self.problem.is_none()
    }
}

fn inspect(
    i: usize,
    plugins: &[Provider],
    by_source: &BTreeMap<String, Vec<usize>>,
    unavailable: &BTreeSet<String>,
    visiting: &mut [bool],
    done: &mut [Option<Resolution>],
) {
    if done[i].is_some() {
        return;
    }
    let p = &plugins[i];
    visiting[i] = true;
    let mut result = Resolution {
        disabled: p.resolved.disabled,
        ..Default::default()
    };
    if p.links
        .source
        .as_deref()
        .and_then(dependencies::canonical)
        .is_some_and(|s| by_source[&s].len() != 1)
    {
        result.problem = Some(format!("{} has an ambiguous GitHub source", p.id()));
    }
    for (url, range, optional) in p.links.all() {
        let indices = by_source
            .get(&dependencies::canonical(url).unwrap())
            .map(Vec::as_slice)
            .unwrap_or_default();
        let mut id = None;
        let mut version = None;
        let state = match indices {
            [] => "missing",
            [j] => {
                let target = &plugins[*j];
                id = Some(target.id());
                version = target.descriptor.version.as_deref();
                if target.resolved.disabled {
                    "disabled"
                } else if !dependencies::matches(range, version) {
                    result.incompatible.push(target.id().to_owned());
                    "incompatible"
                } else if visiting[*j] {
                    "cycle"
                } else {
                    inspect(*j, plugins, by_source, unavailable, visiting, done);
                    let dep = done[*j].as_ref().unwrap();
                    if dep.status.iter().any(|s| s.status == "cycle") {
                        "cycle"
                    } else if !dep.available() || unavailable.contains(target.id()) {
                        "inactive"
                    } else {
                        result.ids.push(target.id().to_owned());
                        result.imports.push(Import {
                            path: target.path.clone(),
                            source: url.into(),
                            version: version.unwrap().into(),
                            provides: target.provides.clone(),
                        });
                        for (claim, source) in &p.yield_to {
                            if source == url {
                                result.yielded.insert(claim.clone(), target.id().into());
                            }
                        }
                        "ready"
                    }
                }
            }
            _ => "ambiguous",
        };
        if (state != "ready" && !optional) || matches!(state, "cycle" | "ambiguous") {
            result
                .problem
                .get_or_insert_with(|| format!("{} requires {url} {range} ({state})", p.id()));
        }
        result
            .status
            .push(Status::new(url, range, optional, state, id, version));
    }
    visiting[i] = false;
    done[i] = Some(result);
}

/// Re-evaluate optional fallbacks when an authority choice drops a dependency.
/// A contradictory choice cannot be allowed to oscillate at startup.
pub(in crate::plugins) fn plan(
    input: &[Provider],
    prefs: &store::CoreSettings,
    picks: &Picks,
) -> Vec<Provider> {
    let mut plugins = input.to_vec();
    let mut by_source = BTreeMap::<String, Vec<usize>>::new();
    for (i, p) in plugins.iter_mut().enumerate() {
        p.resolved.disabled = p
            .page(prefs)
            .map_or(true, |page| page.invalid || p.off(&page.config));
        if let Some(key) = p.links.source.as_deref().and_then(dependencies::canonical) {
            by_source.entry(key).or_default().push(i);
        }
    }
    let mut unavailable = BTreeSet::new();
    let mut previous = BTreeSet::new();
    let mut blocked = BTreeSet::new();
    loop {
        let mut done = vec![None; plugins.len()];
        for (i, p) in plugins.iter().enumerate() {
            if blocked.contains(p.id()) {
                let mut state = p.resolved.clone();
                state.problem = Some(format!("{} cannot replace its own dependency", p.id()));
                state.imports.clear();
                state.yielded.clear();
                done[i] = Some(state);
            }
        }
        let mut visiting = vec![false; plugins.len()];
        for i in 0..plugins.len() {
            inspect(
                i,
                &plugins,
                &by_source,
                &unavailable,
                &mut visiting,
                &mut done,
            );
        }
        for (p, info) in plugins.iter_mut().zip(done) {
            p.resolved = info.unwrap();
        }
        let mut out = BTreeSet::new();
        for slot in Slot::HOST.iter().chain(Slot::MEDIA) {
            let all = plugins
                .iter()
                .filter(|p| p.slot == Some(*slot) && p.resolved.available())
                .map(|p| (p, p.claims(false)))
                .collect();
            out.extend(decide(*slot, all, picks).out);
        }
        if out == unavailable {
            break;
        }
        if previous.len() > plugins.len() || !previous.insert(out.clone()) {
            // A choice can remove the very provider required by the winner.
            // Isolate the consumers of the oscillating providers. Unrelated
            // optional integrations must keep working.
            let changed = out
                .symmetric_difference(&unavailable)
                .collect::<BTreeSet<_>>();
            let before = blocked.len();
            for p in &plugins {
                if p.resolved
                    .status
                    .iter()
                    .any(|s| s.id.as_ref().is_some_and(|i| changed.contains(i)))
                {
                    blocked.insert(p.id().to_string());
                }
            }
            if blocked.len() == before {
                break;
            }
            previous.clear();
        }
        unavailable = out;
    }
    plugins
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(in crate::plugins) struct Row<'a> {
    #[serde(flatten)]
    descriptor: &'a Descriptor<String>,
    source: Option<&'a str>,
    provides: &'a BTreeMap<String, String>,
    claims: &'a BTreeMap<String, Mode>,
    delegated: BTreeMap<String, String>,
    dependency_status: Vec<Status>,
    dependency_error: Option<String>,
}

pub(in crate::plugins) fn report<'a>(
    providers: &'a [Provider],
    prefs: &store::CoreSettings,
    picks: &Picks,
) -> Vec<Row<'a>> {
    providers
        .iter()
        .zip(plan(providers, prefs, picks))
        .map(|(p, r)| Row {
            descriptor: &p.descriptor,
            source: p.links.source.as_deref(),
            provides: &p.provides,
            claims: &p.modes,
            delegated: r.resolved.yielded,
            dependency_status: r.resolved.status,
            dependency_error: r.resolved.problem,
        })
        .collect()
}
