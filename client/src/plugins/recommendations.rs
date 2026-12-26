//! Bounded metadata from an authenticated library. No URLs, host-provided
//! titles, executable artifacts or automatic plugin actions are supported.
use roxmltree::Node;
use std::collections::BTreeSet;

pub(crate) use tsuki_sdk::launch::Feature;
use tsuki_sdk::launch::identifier as token;

// Fail closed on ambiguity without rejecting the ordinary GameStream library.
pub(crate) fn features(root: Node<'_, '_>) -> Option<Vec<Feature>> {
    let mut envelopes = root
        .children()
        .filter(|n| n.has_tag_name("VibeshinePlugins"));
    let envelope = envelopes.next()?;
    if envelopes.next().is_some()
        || envelope.attribute("version") != Some("1")
        || envelope.attributes().len() != 1
        || envelope.range().len() > 8192
    {
        return None;
    }
    let mut seen = BTreeSet::new();
    let mut out = Vec::new();
    for node in envelope.children().filter(|n| n.is_element()) {
        if !node.has_tag_name("Feature")
            || node.has_children()
            || node.attributes().len() != 5
            || out.len() == 16
        {
            return None;
        }
        let read = |key: &str| node.attribute(key).filter(|s| token(s)).map(str::to_owned);
        let id = read("id")?;
        let version = node.attribute("version")?.parse::<u16>().ok()?;
        if version == 0
            || !seen.insert(id.clone())
            || version.to_string() != node.attribute("version")?
        {
            return None;
        }
        out.push(Feature {
            provider: read("provider")?,
            id,
            client: read("client")?,
            version,
            capability: read("capability")?,
        });
    }
    Some(out)
}
