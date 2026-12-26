//! Package identities are data, never filenames, library names or permission to
//! download code. Only the explicit repository commands perform network I/O.
use semver::{Version, VersionReq};
use serde::{
    Deserialize, Deserializer, Serialize,
    de::{self, MapAccess, Visitor},
};
use std::{collections::BTreeMap, fmt};

/// GitHub accounts and repositories are case insensitive. Refs and paths are not.
pub(crate) fn canonical(url: &str) -> Option<String> {
    if url.len() > 512 {
        return None;
    }
    let mut parts = url.strip_prefix("https://github.com/")?.split('/');
    let (owner, repo) = (parts.next()?, parts.next()?);
    let segment = |s: &str| {
        !matches!(s, "" | "." | "..")
            && s.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b))
    };
    if !segment(owner)
        || owner.len() > 39
        || owner.contains(['_', '.'])
        || owner.starts_with('-')
        || owner.ends_with('-')
        || !segment(repo)
        || repo.len() > 100
        || repo.to_ascii_lowercase().ends_with(".git")
    {
        return None;
    }
    let mut id = format!(
        "https://github.com/{}/{}",
        owner.to_ascii_lowercase(),
        repo.to_ascii_lowercase()
    );
    let tail: Vec<_> = parts.collect();
    if !tail.is_empty() {
        if tail.len() < 3
            || tail[0] != "blob"
            || !tail[1..].iter().all(|s| segment(s))
            || !tail.last()?.ends_with(".json")
        {
            return None;
        }
        id.push('/');
        id.push_str(&tail.join("/"));
    }
    Some(id)
}

pub(crate) fn repository(url: &str) -> &str {
    url.split_once("/blob/").map_or(url, |p| p.0)
}

/// Reject duplicate keys before a JSON map can silently discard one constraint.
pub(super) fn unique<'de, D: Deserializer<'de>, V: Deserialize<'de>>(
    d: D,
) -> Result<BTreeMap<String, V>, D::Error> {
    struct Entries<V>(std::marker::PhantomData<V>);
    impl<'de, V: Deserialize<'de>> Visitor<'de> for Entries<V> {
        type Value = BTreeMap<String, V>;
        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("a map with unique keys")
        }
        fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Self::Value, A::Error> {
            let mut out = BTreeMap::new();
            while let Some((k, v)) = map.next_entry()? {
                if out.insert(k, v).is_some() {
                    return Err(de::Error::custom("duplicate key"));
                }
            }
            Ok(out)
        }
    }
    d.deserialize_map(Entries(std::marker::PhantomData))
}

pub(super) type Ranges = BTreeMap<String, String>;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub(super) enum Required {
    Github(#[serde(deserialize_with = "unique")] Ranges),
    // Signed schema-1 receipts issued before URL dependencies.
    Legacy(Vec<String>),
}
impl Default for Required {
    fn default() -> Self {
        Self::Github(Ranges::new())
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct Links {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub commit: Option<String>,
    #[serde(default)]
    pub dependencies: Required,
    #[serde(
        default,
        deserialize_with = "unique",
        skip_serializing_if = "BTreeMap::is_empty"
    )]
    pub optional_dependencies: Ranges,
}
impl Links {
    pub fn required(&self) -> impl Iterator<Item = (&str, &str)> {
        let (urls, ids) = match &self.dependencies {
            Required::Github(m) => (Some(m), None),
            Required::Legacy(v) => (None, Some(v)),
        };
        urls.into_iter()
            .flatten()
            .map(|(k, v)| (k.as_str(), v.as_str()))
            .chain(ids.into_iter().flatten().map(|k| (k.as_str(), "*")))
    }
    pub fn all(&self) -> impl Iterator<Item = (&str, &str, bool)> {
        self.required().map(|(s, r)| (s, r, false)).chain(
            self.optional_dependencies
                .iter()
                .map(|(s, r)| (s.as_str(), r.as_str(), true)),
        )
    }
    pub fn valid(&self, id: &str, managed: bool) -> bool {
        let mut seen = std::collections::BTreeSet::new();
        if let Some(src) = &self.source {
            let Some(key) = canonical(src) else {
                return false;
            };
            seen.insert(key);
        }
        if self.commit.as_ref().is_some_and(|s| {
            self.source.is_none() || s.len() != 40 || !s.bytes().all(|b| b.is_ascii_hexdigit())
        }) {
            return false;
        }
        if let Required::Legacy(ids) = &self.dependencies {
            if !managed || ids.iter().any(|i| !super::manifest::valid_id(i) || i == id) {
                return false;
            }
        }
        self.all().count() <= 64
            && self.all().all(|(s, r, optional)| {
                let key = if !optional && matches!(self.dependencies, Required::Legacy(_)) {
                    s.to_string()
                } else if let Some(url) = canonical(s) {
                    url
                } else {
                    return false;
                };
                seen.insert(key) && r.len() <= 128 && VersionReq::parse(r).is_ok()
            })
    }
    pub fn identifies(&self, url: &str) -> bool {
        self.source
            .as_deref()
            .and_then(canonical)
            .is_some_and(|s| Some(s) == canonical(url))
    }
}
pub(super) fn matches(range: &str, version: Option<&str>) -> bool {
    version
        .and_then(|v| Version::parse(v).ok())
        .is_some_and(|v| VersionReq::parse(range).is_ok_and(|r| r.matches(&v)))
}

#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub(super) struct Status {
    pub source: String,
    pub requirement: String,
    pub optional: bool,
    pub status: &'static str,
    pub id: Option<String>,
    pub version: Option<String>,
    pub releases: String,
}
impl Status {
    pub fn new(
        source: &str,
        range: &str,
        optional: bool,
        status: &'static str,
        id: Option<&str>,
        version: Option<&str>,
    ) -> Self {
        Self {
            source: source.into(),
            requirement: range.into(),
            optional,
            status,
            id: id.map(Into::into),
            version: version.map(Into::into),
            releases: format!("{}/releases", repository(source)),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn repository_and_manifest_are_distinct_identities() {
        assert_eq!(
            canonical("https://github.com/A/B/blob/Main/FX/plugin.json").as_deref(),
            Some("https://github.com/a/b/blob/Main/FX/plugin.json")
        );
        for bad in [
            "http://github.com/a/b",
            "https://github.com@bad/a/b",
            "https://github.com/a/b?c",
            "https://github.com/a/b.git",
            "https://github.com/a/b/",
            "https://github.com/a/b/blob/main/../x.json",
            "https://github.com/a/b/blob/main/%2fx.json",
            "https://github.com/a/b/tree/x",
        ] {
            assert!(canonical(bad).is_none(), "{bad}");
        }
        let links:Links=serde_json::from_str(r#"{"dependencies":{"https://github.com/A/B":"^1"},"optionalDependencies":{"https://github.com/a/b":"*"}} "#).unwrap();
        assert!(!links.valid("test", false));
        assert!(
            serde_json::from_str::<Links>(
                r#"{"dependencies":{"https://github.com/a/b":"*","https://github.com/a/b":"^1"}}"#
            )
            .is_err()
        );
    }
}

/// Only the two hops of an explicit GitHub release asset request are allowed.
/// An ordinary HTTPS index never opts in to redirects.
pub fn release_redirect(request: &str, from: &str, to: &str) -> bool {
    let Some((repo, asset)) = request.split_once("/releases/latest/download/") else {
        return false;
    };
    if canonical(repo).is_none()
        || repository(repo) != repo
        || asset.is_empty()
        || !asset
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
        || !to.bytes().all(|b| b.is_ascii_graphic())
        || to.contains(['#', '\\'])
        || to.len() > 8192
    {
        return false;
    }
    if to.starts_with("https://release-assets.githubusercontent.com/") {
        return from.starts_with("https://github.com/");
    }
    let Some(tag) = to
        .strip_prefix(repo)
        .and_then(|s| s.strip_prefix("/releases/download/"))
        .and_then(|s| s.strip_suffix(asset))
        .and_then(|s| s.strip_suffix('/'))
    else {
        return false;
    };
    from == request
        && !matches!(tag, "" | "." | "..")
        && tag
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b))
}

#[cfg(test)]
#[test]
fn github_release_download_does_not_enable_general_redirects() {
    let req = "https://github.com/example/test/releases/latest/download/index.json";
    let tag = "https://github.com/example/test/releases/download/v1.2/index.json";
    let asset = "https://release-assets.githubusercontent.com/assets/123?token=example";
    assert!(release_redirect(req, req, tag));
    assert!(release_redirect(req, tag, asset));
    for url in [
        "https://github.com/example/other/releases/download/v1.2/index.json",
        "https://release-assets.githubusercontent.com.example.org/a",
        "https://github.com/example/test/releases/download/../index.json",
        "https://github.com/example/test/releases/download/v1.2/other.json",
    ] {
        assert!(!release_redirect(req, req, url));
    }
    assert!(!release_redirect(
        "https://example.com/index.json",
        req,
        asset
    ));
}

/// The operator's receipt for already authenticated bytes. A lock never grants trust.
#[derive(Deserialize, Serialize, PartialEq, Debug, Clone)]
#[serde(deny_unknown_fields)]
pub struct Pin {
    pub source: String,
    pub version: String,
    pub commit: String,
    pub sha256: String,
}
pub type Lock = BTreeMap<String, Pin>;

impl Pin {
    pub fn new(source: &str, version: &str, commit: &str, sha256: &str) -> Result<Self, String> {
        if commit.len() != 40
            || sha256.len() != 64
            || !commit
                .bytes()
                .chain(sha256.bytes())
                .all(|c| c.is_ascii_hexdigit())
            || Version::parse(version).is_err()
        {
            return Err("expected version, full commit and artifact SHA-256".into());
        }
        Ok(Self {
            source: canonical(source).ok_or("invalid GitHub source")?,
            version: version.into(),
            commit: commit.to_ascii_lowercase(),
            sha256: sha256.to_ascii_lowercase(),
        })
    }
}
