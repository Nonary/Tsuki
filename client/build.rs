// The Windows package uses the same binary for tsuki.exe and tsuki-ui-backend.exe.
use std::{env, path::PathBuf, process::Command};

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    println!("cargo:rerun-if-changed=tsuki.rc");
    println!("cargo:rerun-if-changed=../ui/windows/assets/Tsuki.ico");
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    let resource = if env::var("CARGO_CFG_TARGET_ENV").unwrap() == "msvc" {
        println!("cargo:rerun-if-env-changed=RC");
        let mut rc = env::var_os("RC")
            .map(Command::new)
            .or_else(|| find_msvc_tools::find(&env::var("TARGET").unwrap(), "rc.exe"))
            .unwrap_or_else(|| Command::new("rc.exe"));
        let path = out.join("tsuki.res");
        let status = rc
            .arg("/fo")
            .arg(&path)
            .arg("tsuki.rc")
            .status()
            .expect("run Windows resource compiler");
        assert!(status.success(), "compiling Tsuki's icon failed");
        path
    } else {
        println!("cargo:rerun-if-env-changed=WINDRES");
        let path = out.join("tsuki-icon.o");
        let status = Command::new(env::var_os("WINDRES").unwrap_or_else(|| "windres".into()))
            .args(["-O", "coff", "-i", "tsuki.rc", "-o"])
            .arg(&path)
            .status()
            .expect("run windres");
        assert!(status.success(), "compiling Tsuki's icon failed");
        path
    };
    println!("cargo:rustc-link-arg-bin=tsuki={}", resource.display());
}
