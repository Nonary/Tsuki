// Link the implementation into this process. All calls use the public C ABI.
extern crate streaming_abi as _;
use serde_json::json;
use std::process::ExitCode;
use streaming_sdk::Endpoint;
#[cfg(any(windows, test))]
mod downloads;

const APP_ID: &str = "tsuki";

fn register_updates() -> Result<(), Box<dyn std::error::Error>> {
    let channels: serde_json::Value =
        serde_json::from_str(include_str!("../../updates/channels.json"))?;
    #[cfg(windows)]
    let channels = {
        let mut pins = channels;
        if let Some(cache) = downloads::shared() {
            pins["download_cache"] = json!(cache);
        }
        pins
    };
    let mut updates = Endpoint::open("updates", b"{}")?;
    updates.call_json::<bool>(
        "register_client",
        &json!({"id": APP_ID, "channels": channels}),
    )?;
    Ok(())
}

fn main() -> ExitCode {
    // A standalone group has no authority over the user's update profile.
    let group = std::env::args_os()
        .skip(1)
        .take(2)
        .eq(["plugins", "peers-v1"]);
    if !group && let Err(error) = register_updates() {
        eprintln!("Tsuki could not initialize core updates ({error}). Using bundled modules.");
    }
    let config = json!({
        "name": "Tsuki", "id": APP_ID, "version": env!("CARGO_PKG_VERSION"),
        "usbip_env": "TSUKI_USBIP_DEVICE", "haptics_probe_env": "TSUKI_HAPTICS_PROBE",
        "windows_launcher": "UI/Tsuki.exe"
    });
    match Endpoint::open("client", config.to_string().as_bytes())
        .and_then(|mut client| client.call_json_empty::<bool>("main"))
    {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(error) => {
            eprintln!("Tsuki: {error}");
            ExitCode::FAILURE
        }
    }
}
