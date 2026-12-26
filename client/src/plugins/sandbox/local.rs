//! Unsigned admission. The binding identifies the C table, never a path or a
//! host privilege. Store the original bytes separately from signed receipts.
use crate::{
    control::Result,
    plugins::{
        manifest::{Manifest, Setting},
        packaged,
        protocol::Problem,
        settings,
        store::Installed,
    },
};
use openssl::sha::sha256;
use serde::Deserialize;
use serde_json::json;
use std::path::Path;

pub(crate) const SOURCE: &str = "local:sandbox";
pub(crate) const CONTRACT: &str = "sandbox/video-filter/1";
const MAX_BINDING: usize = 64 * 1024;
pub(super) const MAX_IMAGE: usize = 3 * 1024 * 1024;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Binding {
    id: String,
    name: String,
    contract: String,
    version: String,
    #[serde(default)]
    settings: Vec<Setting>,
}

pub(crate) struct Image {
    pub(crate) id: String,
    pub(crate) bytes: Vec<u8>,
}

fn parse(binding: &[u8], image: &[u8]) -> Result<(Manifest, String)> {
    let b: Binding = serde_json::from_slice(binding).map_err(|_| Problem::InvalidPackage)?;
    let machine = match std::env::consts::ARCH {
        "x86_64" => 62u16,
        "aarch64" => 183,
        _ => return Err(Problem::Incompatible.into()),
    };
    if !packaged::valid_core_id(&b.id)
        || !b.id.starts_with("core.video-filter.")
        || b.contract != "video-filter/1"
        || !settings::supported(&b.settings)
        || image.len() < 64
        || !image.starts_with(b"\x7fELF\x02\x01\x01")
        || image[16..18] != 3u16.to_le_bytes() // ET_DYN
        || image[18..20] != machine.to_le_bytes()
    {
        return Err(Problem::InvalidPackage.into());
    }
    let manifest: Manifest = serde_json::from_value(json!({
        "id": format!("local.{}", &b.id[5..]), "name": b.name, "version": b.version,
        "description": "Local native filter. Receives decoded pictures and frame timing.",
        "publisher": "Unsigned local plugin", "category": "Video", "contract": CONTRACT,
        "platforms": ["linux"], "settings": b.settings, "sha256": hex::encode(sha256(image))
    }))?;
    manifest.validate().map_err(|_| Problem::InvalidPackage)?;
    Ok((manifest, b.id))
}

pub(crate) fn import(binding: &Path, library: &Path) -> Result<Installed> {
    let read = |path: &Path, limit| {
        crate::plugins::bounded_file(path, limit).map_err(|_| Problem::InvalidPackage)
    };
    let declaration = read(binding, MAX_BINDING)?;
    let image = read(library, MAX_IMAGE)?;
    let (manifest, _) = parse(&declaration, &image)?;
    Ok(Installed {
        manifest,
        repo: SOURCE.to_owned(),
        bytes: hex::encode(image),
        local_binding: Some(String::from_utf8(declaration)?),
        enabled: false,
        key: String::new(),
        signature: String::new(),
        receipt: String::new(),
        config: Default::default(),
    })
}

pub(crate) fn checked(item: &Installed) -> Result<Image> {
    let binding = item
        .local_binding
        .as_deref()
        .ok_or(Problem::DamagedPackage)?;
    if item.repo != SOURCE
        || !item.key.is_empty()
        || !item.signature.is_empty()
        || !item.receipt.is_empty()
        || item.bytes.len() > MAX_IMAGE * 2
        || binding.len() > MAX_BINDING
    {
        return Err(Problem::DamagedPackage.into());
    }
    let bytes = hex::decode(&item.bytes).map_err(|_| Problem::DamagedPackage)?;
    let (manifest, id) = parse(binding.as_bytes(), &bytes).map_err(|_| Problem::DamagedPackage)?;
    if item.manifest != manifest {
        return Err(Problem::DamagedPackage.into());
    }
    Ok(Image { id, bytes })
}
