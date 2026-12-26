//! Install the package filesystem policy before any host, session, pacing,
//! media or audio plugin can run. This restriction is inherited by children.
//! Installed, untrusted code needs its own process with a narrower policy.
use crate::control::Result;
use std::{
    env,
    ffi::CString,
    fs,
    os::unix::ffi::OsStrExt,
    path::{Path, PathBuf},
};

unsafe extern "C" {
    fn m7_sandbox_client(
        paths: *const *const libc::c_char,
        access: *const u32,
        count: usize,
    ) -> i32;
    fn m7_create_guest() -> i32;
}

// The FD is held until this one-session backend exits. Only the native
// worker may join the namespace. A failed request never falls back to host UID.
static GUEST: std::sync::OnceLock<i32> = std::sync::OnceLock::new();
static ACTIVE: std::sync::OnceLock<()> = std::sync::OnceLock::new();

// Keep future plugin entry points from accidentally bypassing the startup
// policy when a command is added to the CLI.
#[cfg(not(test))]
pub(super) fn require_package_policy() -> Result<()> {
    if ACTIVE.get().is_none() && enabled() {
        return Err("package plugin sandbox was not initialized".into());
    }
    Ok(())
}

fn prepare_guest() -> i32 {
    if let Some(fd) = env::var_os("M7_PLUGIN_USERNS_FD") {
        let Some(fd) = fd
            .to_str()
            .and_then(|s| s.parse::<i32>().ok())
            .filter(|fd| *fd >= 3)
        else {
            return -1;
        };
        // SAFETY: this is the launcher's namespace descriptor inherited at exec.
        if unsafe { libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) } < 0 {
            return -1;
        }
        return fd;
    }
    // SAFETY: the helper forks and reaps a trusted mapping process before
    // entering the filesystem sandbox. It returns a CLOEXEC fd or -1.
    unsafe { m7_create_guest() }
}

pub(crate) fn enabled() -> bool {
    env::var_os("M7_PLUGIN_SANDBOX").as_deref() != Some(std::ffi::OsStr::new("off"))
}

pub(crate) fn enter(args: &[&str]) -> Result<()> {
    let Some(&command) = args.first() else {
        return Ok(());
    };
    if !enabled()
        || !(crate::session::host_operation(command)
            || matches!(
                command,
                "stream"
                    | "demo-video"
                    | "data-stream-v1"
                    | "video-fixture"
                    | "audio-fixture"
                    | "input-status"
                    | "--local-audio-worker"
                    | "--audio-worker"
            )
            || matches!(args, ["plugins", "check-media"]))
    {
        return Ok(());
    }
    let exe = env::current_exe()?;
    let package = exe.parent().ok_or("missing package")?;
    let plugins = package.join("core-plugins");
    if args.contains(&"--managed-plugins")
        && env::var("M7_PLUGIN_GUEST_ADMIN").as_deref() == Ok("on")
    {
        GUEST.get_or_init(prepare_guest);
    }
    let mut paths = Vec::new();
    let mut access = Vec::new();
    let mut add = |path: &Path, kind| -> Result<()> {
        paths.push(CString::new(path.as_os_str().as_bytes())?);
        access.push(kind);
        Ok(())
    };
    add(&exe, 1)?;
    if plugins.try_exists()? {
        add(&plugins, 0)?;
    }
    if package.join("portable.dat").try_exists()? {
        add(&package.join("portable.dat"), 0)?;
    }
    if let Some(root) = crate::storage::existing_plugin_root()? {
        add(&root, 0)?;
        let scratch = root.join("runtime");
        if scratch.try_exists()? {
            add(&scratch, 2)?;
        }
    }
    if command == "stream" || crate::session::host_operation(command) {
        let profiles = crate::storage::pairing_root()?;
        if matches!(command, "pair" | "ui-pair-v1") {
            std::os::unix::fs::DirBuilderExt::mode(fs::DirBuilder::new().recursive(true), 0o700)
                .create(&profiles)?;
        }
        if profiles.try_exists()? {
            add(&profiles, 2)?;
        }
    }
    if let ["video-fixture", path, ..] = args {
        add(Path::new(path), 0)?;
    }
    if matches!(command, "stream" | "demo-video" | "video-fixture") {
        for arg in args.iter().skip(match command {
            "stream" => 3,
            "demo-video" => 1,
            _ => 2,
        }) {
            if let Some(value) = arg.strip_prefix("--trace-dir=") {
                let dir = PathBuf::from(value);
                if !dir.is_absolute() || dir.parent().is_none() {
                    return Err("invalid plugin diagnostics directory".into());
                }
                fs::create_dir_all(&dir)?;
                add(&dir, 2)?;
            } else if let Some(key) = arg.strip_prefix("--plugin-key=") {
                add(Path::new(key), 0)?;
            } else if let Some(dir) = arg
                .strip_prefix("--post-process=")
                .or_else(|| arg.strip_prefix("--pad-map="))
                .filter(|path| !path.starts_with("core."))
            {
                for name in ["module.m7", "module.sig"] {
                    add(&Path::new(dir).join(name), 0)?;
                }
            }
        }
    }
    let xauthority = env::var_os("XAUTHORITY").map(PathBuf::from).or_else(|| {
        env::var_os("DISPLAY")?;
        Some(PathBuf::from(env::var_os("HOME")?).join(".Xauthority"))
    });
    if let Some(path) = xauthority
        && path.is_file()
    {
        add(&path, 0)?;
    }
    let names: Vec<_> = paths.iter().map(|p| p.as_ptr()).collect();
    // SAFETY: both arrays contain exactly count entries. CString storage stays
    // alive for the synchronous syscall setup. No pointer is retained.
    if unsafe { m7_sandbox_client(names.as_ptr(), access.as_ptr(), names.len()) } != 0 {
        return Err(format!(
            "could not apply plugin sandbox: {}",
            std::io::Error::last_os_error()
        )
        .into());
    }
    ACTIVE.get_or_init(|| ());
    eprintln!("[plugins] package filesystem sandbox active");
    Ok(())
}

pub(crate) mod local;
pub(crate) mod worker;
