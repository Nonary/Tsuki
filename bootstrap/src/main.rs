use std::{
    env,
    ffi::OsString,
    fs::File,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, Instant},
};
use streaming_bootstrap::{Result, Store, directory, read};
use tsuki_bootstrap::{CHANNEL, SHADOW, trust};

fn location(seed: &Path) -> Result<PathBuf> {
    #[cfg(windows)]
    let home = {
        match std::fs::symlink_metadata(seed.join("portable.dat")) {
            Ok(_) => {
                if !streaming_bootstrap::plain(&seed.join("portable.dat"))?.is_file() {
                    return Err("bad portable marker".into());
                }
                let data = seed.join("data");
                directory(&data)?;
                return Ok(data.join(".generations"));
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => return Err(e.into()),
        }
        PathBuf::from(env::var_os("LOCALAPPDATA").ok_or("missing local profile")?)
    };
    #[cfg(unix)]
    let home = {
        let _ = seed;
        env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or(
                PathBuf::from(env::var_os("HOME").ok_or("missing home")?).join(".local/state"),
            )
    };
    if !home.is_absolute() {
        return Err("expected absolute state directory".into());
    }
    #[cfg(feature = "qualification")]
    let channel = "qualification";
    #[cfg(not(feature = "qualification"))]
    let channel = CHANNEL;
    Ok(home.join("Tsuki/v1").join(channel))
}

fn run(image: &Path, gui: bool, backend: bool) -> Command {
    #[cfg(windows)]
    let cmd = Command::new(image.join(if gui {
        "UI/Tsuki.exe"
    } else if backend {
        "tsuki-ui-backend.exe"
    } else {
        "tsuki.exe"
    }));
    #[cfg(unix)]
    let cmd = {
        let _ = backend;
        let mut c = Command::new(image.join("launch"));
        if !gui {
            c.arg("--tsuki-backend");
        }
        c
    };
    cmd
}

fn probe(image: &Path) -> Result<()> {
    let sandbox = tempfile::tempdir()?;
    let deadline = Instant::now() + Duration::from_secs(40);
    for (gui, arg) in [(false, "fixture"), (true, "--smoke-test")] {
        let mut cmd = run(image, gui, false);
        cmd.arg(arg)
            .current_dir(image)
            .env_remove("STREAMING_LAUNCH_V1")
            .env_remove("STREAMING_MODULES")
            .env("QT_QPA_PLATFORM", "offscreen")
            .env("QT_QUICK_BACKEND", "software")
            .stdin(Stdio::null())
            .stdout(Stdio::null());
        #[cfg(unix)]
        for name in [
            "HOME",
            "XDG_CONFIG_HOME",
            "XDG_RUNTIME_DIR",
            "XDG_DATA_HOME",
            "XDG_STATE_HOME",
            "XDG_CACHE_HOME",
        ] {
            cmd.env(name, sandbox.path());
        }
        #[cfg(windows)]
        {
            let _ = &sandbox;
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(0x08000000);
        }
        let mut child = cmd.spawn()?;
        loop {
            if let Some(exit) = child.try_wait()? {
                if !exit.success() {
                    return Err(format!("startup check failed {arg}: {exit}").into());
                }
                break;
            }
            if Instant::now() >= deadline {
                let _ = child.kill();
                let _ = child.wait();
                return Err("startup check timed out".into());
            }
            std::thread::sleep(Duration::from_millis(40));
        }
    }
    Ok(())
}
fn execute() -> Result<i32> {
    let exe = env::current_exe()?;
    let dir = exe.parent().ok_or("no program directory")?;
    let gui = if cfg!(windows) {
        dir.ends_with("UI")
    } else {
        exe.ends_with("launch") || exe.ends_with("tsuki-launcher")
    };
    let seed = if cfg!(windows) && gui {
        dir.parent().ok_or("no root")?
    } else {
        dir
    };
    let args: Vec<OsString> = env::args_os().skip(1).collect();
    #[cfg(unix)]
    let _managed = if seed.join(".nonary-install.json").try_exists()? {
        let lock = File::open(seed.join("../.Tsuki.lock"))?;
        lock.try_lock_shared()?;
        Some(lock)
    } else {
        None
    };
    let root = location(seed)?;
    directory(&root)?;
    let mut store = Store::open(&root, seed, trust(), SHADOW)?;
    let lease = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(root.join("session.lock"))?;
    let op = args.first().is_some_and(|x| x == "generation");
    if op {
        match args.get(1).and_then(|v| v.to_str()) {
            Some("status") if args.len() == 2 => {
                store.verify(&store.state().active)?;
            }
            Some("rollback") if args.len() == 2 => {
                lease.try_lock()?;
                store.rollback()?;
            }
            Some("stage") if args.len() == 3 => {
                let feed = Path::new(&args[2]);
                store.stage(
                    &read(&feed.join("generation.v1"))?,
                    File::open(feed.join("image.bin"))?,
                )?;
            }
            Some(action @ ("check" | "update")) if args.len() <= 3 => {
                let image = store.verify(&store.state().active)?;
                lease.lock_shared()?;
                drop(store);
                let mut cmd = Command::new(image.join(if cfg!(windows) {
                    "tsuki-update.exe"
                } else {
                    "tsuki-update"
                }));
                cmd.env_remove("STREAMING_LAUNCH_V1")
                    .arg(action)
                    .arg(CHANNEL)
                    .args(&args[2..]);
                return Ok(cmd.status()?.code().unwrap_or(1));
            }
            _ => {
                return Err(
                    "generation status | check [FEED] | update [FEED] | stage DIRECTORY | rollback"
                        .into(),
                );
            }
        }
        println!("{}", serde_json::to_string(store.state())?);
        return Ok(0);
    }
    let idle = match lease.try_lock() {
        Ok(()) => true,
        Err(std::fs::TryLockError::WouldBlock) => false,
        Err(e) => return Err(e.into()),
    };
    let image = store.select(idle, probe)?;
    if idle {
        lease.unlock()?;
    }
    lease.lock_shared()?;
    drop(store);
    let mut cmd = run(&image, gui, exe.ends_with("tsuki-ui-backend.exe"));
    cmd.args(args);
    Ok(cmd.status()?.code().unwrap_or(1))
}
fn main() {
    std::process::exit(match execute() {
        Ok(code) => code,
        Err(e) => {
            eprintln!("Tsuki bootstrap: {e}");
            1
        }
    })
}
