fn main() -> std::process::ExitCode {
    streaming_client::Application::new("Tsuki", "moonlight-7")
        .version(env!("CARGO_PKG_VERSION"))
        .usbip_from_env("TSUKI_USBIP_DEVICE")
        .haptics_probe_from_env("TSUKI_HAPTICS_PROBE")
        .windows_launcher("UI/Moonlight7.exe")
        .main()
}
