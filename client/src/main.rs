fn main() -> std::process::ExitCode {
    streaming_client::Application::new("Tsuki", "moonlight-7")
        .version(env!("CARGO_PKG_VERSION"))
        .windows_launcher("UI/Moonlight7.exe")
        .main()
}
