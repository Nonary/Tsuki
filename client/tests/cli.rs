use std::{io, net::TcpListener, process::Command};

#[test]
fn unpaired_quit_is_rejected_without_contacting_the_host() {
    let profile = tempfile::tempdir().unwrap();
    let host = TcpListener::bind("127.0.0.1:0").unwrap();
    host.set_nonblocking(true).unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_moonlight-7"))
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
    let output = Command::new(env!("CARGO_BIN_EXE_moonlight-7"))
        .args(["list-apps", "192.0.2.1"])
        .env("LOCALAPPDATA", profile.path())
        .env("XDG_CONFIG_HOME", profile.path())
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert!(String::from_utf8_lossy(&output.stderr).contains("no authenticated pairing profile"));
}
