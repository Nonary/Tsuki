use std::{io, net::TcpListener, process::Command};

#[test]
fn unpaired_quit_is_rejected_without_contacting_the_host() {
    let profile = tempfile::tempdir().unwrap();
    let host = TcpListener::bind("127.0.0.1:0").unwrap();
    host.set_nonblocking(true).unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_tsuki"))
        .args(["quit", &host.local_addr().unwrap().to_string()])
        .env("LOCALAPPDATA", profile.path())
        .env("XDG_CONFIG_HOME", profile.path())
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert!(String::from_utf8_lossy(&output.stderr).contains("no authenticated pairing profile"));
    assert_eq!(host.accept().unwrap_err().kind(), io::ErrorKind::WouldBlock);
}

#[test]
fn app_listing_does_not_fall_back_to_an_unpaired_endpoint() {
    let profile = tempfile::tempdir().unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_tsuki"))
        .args(["list-apps", "192.0.2.1"])
        .env("LOCALAPPDATA", profile.path())
        .env("XDG_CONFIG_HOME", profile.path())
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert!(String::from_utf8_lossy(&output.stderr).contains("no authenticated pairing profile"));
}

#[test]
fn core_update_channel_persists_and_operator_pins_take_precedence() {
    let profile = tempfile::tempdir().unwrap();
    let home = profile.path();
    let custom = home.join("custom.json");
    std::fs::write(&custom, "{}").unwrap();
    let updater = |args: &[&str], override_pins: bool| {
        let mut cmd = Command::new(env!("CARGO_BIN_EXE_tsuki"));
        cmd.args(["modules", "updater"])
            .args(args)
            .env_remove("STREAMING_MODULES")
            .env_remove("STREAMING_MODULAR_CLIENT")
            .env("STREAMING_CORE_SANDBOX", "on")
            .env("LOCALAPPDATA", home)
            .env("HOME", home)
            .env("XDG_DATA_HOME", home.join("data"))
            .env("XDG_CONFIG_HOME", home.join("config"));
        if override_pins {
            cmd.env("STREAMING_MODULES", &custom);
        }
        let output = cmd.output().unwrap();
        assert!(output.status.success(), "{output:?}");
        serde_json::from_slice::<serde_json::Value>(&output.stdout).unwrap()
    };
    let initial = updater(&["status"], false);
    assert_eq!(initial["channel"], "stable");
    let input = if cfg!(any(windows, target_os = "linux")) {
        "client.worker.input-policy"
    } else {
        "client.input.policy"
    };
    assert!(
        initial["modules"]
            .as_array()
            .unwrap()
            .iter()
            .any(|entry| { entry["id"] == input && entry["configured"] == true })
    );
    for channel in ["pre-release", "stable", "pre-release"] {
        assert_eq!(updater(&["channel", channel], false)["channel"], channel);
        assert_eq!(updater(&["status"], false)["channel"], channel);
    }
    let pinned = updater(&["status"], true);
    assert!(pinned["channel"].is_null());
    assert!(
        pinned["modules"]
            .as_array()
            .unwrap()
            .iter()
            .all(|entry| entry["configured"] == false)
    );
    assert_eq!(updater(&["status"], false)["channel"], "pre-release");
}
