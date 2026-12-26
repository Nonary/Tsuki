//! Optional release lock for URL-addressable native providers. The package is
//! already trusted. Pins enforce repeatable selection without network access.
use super::*;
use dependencies::{Lock, Pin};
use std::io::Read;

pub(crate) fn release_lock(commit: Option<&str>) -> Result<Lock> {
    generate(&inventory(), commit, None)
}

pub(super) fn generate(
    providers: &[Provider],
    commit: Option<&str>,
    locked: Option<&Lock>,
) -> Result<Lock> {
    let mut entries = Lock::new();
    let mut sources = BTreeSet::new();
    let mut unstamped = BTreeSet::new();
    for p in providers {
        let Some(source) = p.links.source.as_deref() else {
            continue;
        };
        let installed = locked.and_then(|l| l.get(p.id()));
        if p.links.commit.is_none() {
            unstamped.insert(
                dependencies::repository(&dependencies::canonical(source).ok_or("invalid source")?)
                    .to_owned(),
            );
        }
        let revision = p
            .links
            .commit
            .as_deref()
            .or(commit)
            .or_else(|| installed.map(|r| r.commit.as_str()))
            .ok_or_else(|| format!("{} needs a full source commit to pin this release", p.id()))?;
        let mut file = fs::File::open(p.path())?;
        let mut hash = openssl::sha::Sha256::new();
        let mut buf = [0u8; 32768];
        loop {
            let n = file.read(&mut buf)?;
            if n == 0 {
                break;
            }
            hash.update(&buf[..n]);
        }
        let digest = hash
            .finish()
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect::<String>();
        let pin = Pin::new(
            source,
            p.descriptor
                .version
                .as_deref()
                .ok_or("missing release version")?,
            revision,
            &digest,
        )?;
        if !sources.insert(pin.source.clone()) || entries.insert(p.id().into(), pin).is_some() {
            return Err(format!("ambiguous plugin release for {}", p.id()).into());
        }
    }
    if commit.is_some() && unstamped.len() > 1 {
        return Err("set commit in each binding when pinning multiple repositories".into());
    }
    Ok(entries)
}

pub(super) fn verify(providers: &[Provider], data: &[u8]) -> Result<()> {
    #[derive(Deserialize)]
    struct Pins(#[serde(deserialize_with = "dependencies::unique")] Lock);
    let Pins(expected) = serde_json::from_slice(data)?;
    if generate(providers, None, Some(&expected))? != expected {
        return Err("packaged plugins differ from plugins.lock.json".into());
    }
    Ok(())
}
