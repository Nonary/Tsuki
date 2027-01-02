//! Replaceable transport. The frozen launcher never makes network requests.
#![forbid(unsafe_code)]
// Static glibc may load a second libc through NSS when resolving the feed host.
#[cfg(all(target_os = "linux", target_env = "gnu", target_feature = "crt-static"))]
compile_error!("Build the standalone Linux HTTPS updater with x86_64-unknown-linux-musl");
use std::{
    env,
    fs::{self, File},
    io::Read,
    path::Path,
    time::Duration,
};
use streaming_bootstrap::{MAX_IMAGE, MAX_METADATA, Result, Store};
use tsuki_bootstrap::{CHANNEL, PLATFORM, trust};
fn fetch(feed: &str, name: &str, limit: u64) -> Result<Vec<u8>> {
    if feed.starts_with("https://") {
        return streaming_updates::fetch_https(feed, name, limit as usize);
    }
    let mut bytes = Vec::new();
    File::open(Path::new(feed).join(name))?
        .take(limit + 1)
        .read_to_end(&mut bytes)?;
    if bytes.len() as u64 > limit {
        return Err("oversized resource".into());
    }
    Ok(bytes)
}
fn update() -> Result<()> {
    let args = env::args().skip(1).collect::<Vec<_>>();
    let [action, channel, rest @ ..] = args.as_slice() else {
        return Err("expected action and channel".into());
    };
    if !matches!(action.as_str(), "tick" | "check" | "update")
        || channel != CHANNEL
        || rest.len() > 1
    {
        return Err("unsupported action or channel".into());
    }
    let exe = env::current_exe()?;
    let image = exe.parent().ok_or("missing image")?;
    let root = image
        .parent()
        .and_then(Path::parent)
        .ok_or("missing store")?;
    let floor = Store::running(image, trust())?.state().floor;
    let automatic = action == "tick";
    let last = root.join("last-check");
    if automatic {
        if env::var_os("STREAMING_MODULES").is_some()
            || fs::metadata(&last)
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age < Duration::from_secs(21600))
        {
            return Ok(());
        }
        let marker = tempfile::NamedTempFile::new_in(root)?;
        marker.persist(&last)?;
    }
    let feed=rest.first().cloned().or_else(||env::var("TSUKI_RELEASE_FEED").ok())
        .unwrap_or_else(||format!("https://github.com/Nonary/Tsuki-Modules/releases/download/process-v1-{CHANNEL}-{PLATFORM}"));
    let raw = fetch(&feed, "generation.v1", MAX_METADATA)?;
    let offer = trust().inspect(&raw)?;
    if !automatic {
        println!(
            "{}",
            serde_json::to_string(
                &serde_json::json!({"offer":offer,"available":offer.sequence>floor})
            )?
        );
    }
    if offer.sequence <= floor || action == "check" {
        return Ok(());
    }
    let bytes = fetch(&feed, "image.bin", MAX_IMAGE)?;
    let mut store = Store::running(image, trust())?;
    store.stage(&raw, &bytes[..])?;
    Ok(())
}
fn main() {
    if let Err(e) = update() {
        eprintln!("Tsuki updates: {e}");
        std::process::exit(1);
    }
}
