const APP_ID: &str = "moonlight-7";

fn register_updates() -> streaming_updates::Result<()> {
    if std::env::var_os("STREAMING_MODULES").is_some() {
        return Ok(());
    }
    // Share the SDK's validated per-user or portable profile. Keep signed core
    // selections beside the plugin directory and trust only the compiled pins.
    let profile = streaming_plugins::storage::ensure_plugin_root(&Default::default(), APP_ID)?;
    streaming_updates::updater::register_channels(
        include_str!("../../updates/channels.json"),
        profile.with_file_name("module-channels.json"),
    )
}

fn main() -> std::process::ExitCode {
    if let Err(error) = register_updates() {
        eprintln!("Tsuki could not initialize core updates ({error}). Using bundled modules.");
    }
    streaming_client::Application::new("Tsuki", APP_ID)
        .version(env!("CARGO_PKG_VERSION"))
        .usbip_from_env("TSUKI_USBIP_DEVICE")
        .haptics_probe_from_env("TSUKI_HAPTICS_PROBE")
        .windows_launcher("UI/Moonlight7.exe")
        .main()
}
