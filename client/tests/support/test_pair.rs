//! Disposable identity for a loopback tripwire. Setup on Unix only: Windows
//! pairing profiles are protected with DPAPI and are deliberately not copied.
use openssl::{
    asn1::Asn1Time,
    bn::BigNum,
    hash::MessageDigest,
    pkey::PKey,
    rsa::Rsa,
    x509::{X509, X509NameBuilder},
};
use std::{
    fs,
    io::{self, Write},
    net::{SocketAddr, TcpListener},
    os::unix::fs::OpenOptionsExt,
    path::Path,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

pub fn install(home: &Path, host: SocketAddr) {
    let key = PKey::from_rsa(Rsa::generate(2048).unwrap()).unwrap();
    let mut name = X509NameBuilder::new().unwrap();
    name.append_entry_by_text("CN", "Disposable local tripwire")
        .unwrap();
    let name = name.build();
    let mut cert = X509::builder().unwrap();
    cert.set_version(2).unwrap();
    cert.set_serial_number(&BigNum::from_u32(1).unwrap().to_asn1_integer().unwrap())
        .unwrap();
    cert.set_issuer_name(&name).unwrap();
    cert.set_subject_name(&name).unwrap();
    cert.set_pubkey(&key).unwrap();
    cert.set_not_before(&Asn1Time::days_from_now(0).unwrap())
        .unwrap();
    cert.set_not_after(&Asn1Time::days_from_now(1).unwrap())
        .unwrap();
    cert.sign(&key, MessageDigest::sha256()).unwrap();
    let cert = hex::encode(cert.build().to_der().unwrap());
    let profile = format!(
        "moonlight-7-profile-v1\nTEST\n{}\n0102030405060708\n{cert}\n{}\n{cert}\n",
        host.port(),
        hex::encode(key.private_key_to_der().unwrap())
    );
    let dir = home.join("config/moonlight-7");
    fs::create_dir_all(&dir).unwrap();
    let file = dir.join(format!("{}_{}.pair", host.ip(), host.port()));
    fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(file)
        .unwrap()
        .write_all(profile.as_bytes())
        .unwrap();
}

pub fn assert_connects(mut command: Command, host: TcpListener) {
    let endpoint = host.local_addr().unwrap().to_string();
    let mut child = command
        .args(["stream", &endpoint, "1", "--managed-plugins"])
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let until = Instant::now() + Duration::from_secs(5);
    loop {
        match host.accept() {
            Ok(_) => break, // closed immediately; never finish TLS, send a PIN, or launch a session
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
            Err(e) => panic!("tripwire listener: {e}"),
        }
        if let Some(status) = child.try_wait().unwrap() {
            panic!(
                "healthy control exited before connecting ({status}): {}",
                io::read_to_string(child.stderr.take().unwrap()).unwrap()
            );
        }
        if Instant::now() >= until {
            let _ = child.kill();
            child.wait().unwrap();
            panic!("healthy control never reached the tripwire host");
        }
        thread::sleep(Duration::from_millis(10));
    }
    assert!(!child.wait().unwrap().success());
}
