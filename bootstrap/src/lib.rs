#![forbid(unsafe_code)]
use streaming_bootstrap::Trust;
pub const CHANNEL: &str = "pre-release";
#[cfg(windows)]
pub const PLATFORM: &str = "windows-x64";
#[cfg(target_os = "linux")]
pub const PLATFORM: &str = "linux-x64";
#[cfg(feature = "qualification")]
const KEY: &str = env!("TSUKI_TEST_PUBLIC_KEY");
#[cfg(not(feature = "qualification"))]
const KEY: &str = include_str!("../pre-release.pub");

#[cfg(windows)]
pub const SHADOW: &[&str] = &["UI/Tsuki.exe", "tsuki.exe", "tsuki-ui-backend.exe"];
#[cfg(target_os = "linux")]
pub const SHADOW: &[&str] = &["launch", "tsuki", "tsuki-launcher"];
pub fn trust() -> Trust<'static> {
    #[cfg(windows)]
    let (scope, required) = (
        "Tsuki/process-v1/windows-x64/pre-release",
        &[
            "UI/Tsuki.exe",
            "tsuki.exe",
            "tsuki-ui-backend.exe",
            "tsuki-update.exe",
        ][..],
    );
    #[cfg(target_os = "linux")]
    let (scope, required) = (
        "Tsuki/process-v1/linux-x64/pre-release",
        &[
            "launch",
            "desktop",
            "tsuki",
            "tsuki-launcher",
            "tsuki-update",
        ][..],
    );
    Trust {
        scope,
        key: KEY.trim(),
        required,
    }
}
