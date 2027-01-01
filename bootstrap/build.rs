use std::{env, path::PathBuf, process::Command};
fn main() {
    if env::var("CARGO_CFG_TARGET_OS").unwrap() != "windows" {
        return;
    }
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    let res = out.join("bootstrap.o");
    println!("cargo:rerun-if-changed=bootstrap.rc");
    println!("cargo:rerun-if-changed=../packaging/windows/setup/brand.ico");
    println!("cargo:rerun-if-changed=../packaging/windows/setup/setup.manifest");
    assert!(
        Command::new(env::var("WINDRES").unwrap_or_else(|_| "x86_64-w64-mingw32-windres".into()))
            .args(["-i", "bootstrap.rc", "-O", "coff", "-o"])
            .arg(&res)
            .status()
            .unwrap()
            .success()
    );
    println!("cargo:rustc-link-arg-bins={}", res.display());
}
