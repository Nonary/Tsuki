//! Two independent paired loopback libraries. Stop before native playback.
use super::{Options, provider};
use crate::{
    control::{Cancellation, Endpoint, Paired, Result, protocol_tests::Peer},
    plugins::{actions, packaged::Preferences},
};
use std::{env, fs, process::Command, thread};

#[test]
fn authorize_between_paired_libraries() -> Result<()> {
    // The real profile and settings readers use process-wide paths. Never
    // change them in a running test suite or touch the developer's profiles.
    const CHILD: &str = "M7_TEST_PAIRED_LIBRARIES";
    if env::var_os(CHILD).is_none() {
        let home = tempfile::tempdir()?;
        let mut cmd = Command::new(env::current_exe()?);
        for var in [
            CHILD,
            "HOME",
            "XDG_CONFIG_HOME",
            "XDG_DATA_HOME",
            "LOCALAPPDATA",
        ] {
            cmd.env(var, home.path());
        }
        let result = cmd
            .args(["--exact", thread::current().name().unwrap(), "--nocapture"])
            .current_dir(home.path())
            .output()?;
        assert!(
            result.status.success() && home.path().join("passed").exists(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        return Ok(());
    }
    let home = std::path::PathBuf::from(env::var_os(CHILD).unwrap());
    assert_eq!(home.canonicalize()?, env::current_dir()?.canonicalize()?);
    assert_eq!(crate::storage::pairing_root()?, home.join("moonlight-7"));
    assert!(
        !env::current_exe()?
            .with_file_name("portable.dat")
            .try_exists()?
    );
    fs::create_dir(home.join("moonlight-7"))?;
    let settings = crate::storage::ensure_plugin_root()?;
    assert!(settings.starts_with(&home));

    let source = Endpoint::parse("127.0.0.1:47989")?;
    let destination = Endpoint::parse("127.0.0.1:48189")?;
    let first = Peer::installed(source, "first")?;
    let second = Peer::installed(destination, "second")?;
    let configure = |on| {
        fs::write(
            settings.join("core-settings-v1.json"),
            serde_json::json!({
                "core.multiseat": {"enabled": on, "port": destination.0.port()}
            })
            .to_string(),
        )
    };
    configure(true)?;
    let info = r#"<hostname>test</hostname><uniqueid>first</uniqueid><PairStatus>1</PairStatus>
        <appversion>7.1.0.0</appversion><state>TEST_SERVER_FREE</state><currentgame>0</currentgame>
        <VibeshinePairedSessionControl>1</VibeshinePairedSessionControl>
        <VibeshinePlugins version="1"><Feature provider="multiuser" id="multiseat" version="1" client="core.multiseat" capability="console"/></VibeshinePlugins>"#;
    let idle = info
        .replace("first", "second")
        .replace("console", "isolated");
    let busy = idle
        .replace("SERVER_FREE", "SERVER_BUSY")
        .replace(">0<", ">42<");
    let app =
        "<App><ID>42</ID><AppTitle>Mix</AppTitle><VibeshineAppKey>0161</VibeshineAppKey></App>";

    // Read the actual request from the local menu after checking both peers.
    let (library, rows) = thread::scope(|scope| -> Result<_> {
        let replies = scope.spawn(|| -> Result<_> {
            first.reply("serverinfo", info)?;
            second.reply("serverinfo", &idle)
        });
        let library = Paired::open(source)?.server()?;
        let rows = actions::library(source, &library)?;
        replies.join().unwrap()?;
        Ok((library, rows))
    })?;
    let row = rows.iter().find(|r| r["remote"] == true).unwrap();
    let request = row["request"].as_str().unwrap();
    let authorize = |state: &str, catalog: &str| {
        thread::scope(|scope| -> Result<_> {
            let replies = scope.spawn(|| -> Result<_> {
                first.reply("serverinfo", info)?;
                first.reply("applist", app)?;
                second.reply("serverinfo", state)?;
                second.reply("serverinfo", state)?;
                second.reply("applist", catalog)
            });
            let mut options = Options::default();
            options.library_host = Some("first".into());
            options.action = Some(request.into());
            options.host_speakers = true;
            options.pad.background = true;
            let mut prefs = Preferences::default();
            let result = provider::select(&mut prefs)?.authorize(
                &source.0.to_string(),
                "42",
                &mut options,
                &mut prefs,
            );
            replies.join().unwrap()?;
            result?;
            assert!(options.focused && options.mute_inactive);
            assert!(!options.host_speakers && !options.pad.background);
            Ok(options.resume_requested)
        })
    };
    assert_eq!(authorize(&idle, app)?, Some(false));
    assert_eq!(authorize(&busy, app)?, Some(true));
    for changed in [app.replace("0161", "0162"), app.replace("0161", "")] {
        let err = authorize(&idle, &changed).unwrap_err();
        assert!(
            err.to_string()
                .contains("does not match the destination library")
        );
    }

    let dest = Paired::open(destination)?;
    let selected = actions::resolve(&mut Preferences::default(), source, &library, request)?;
    let recheck = |source_info: &str| {
        thread::scope(|scope| -> Result<()> {
            let replies = scope.spawn(|| -> Result<_> {
                second.reply("serverinfo", &idle)?;
                first.reply("serverinfo", source_info)
            });
            let result = selected.revalidate(&dest, &Cancellation::default());
            replies.join().unwrap()?;
            result
        })
    };
    recheck(info)?;
    assert!(recheck(&info.replace("PairStatus>1", "PairStatus>0")).is_err());
    configure(false)?;
    assert!(recheck(info).is_err());
    first.assert_idle();
    second.assert_idle();
    fs::write(home.join("passed"), [])?;
    Ok(())
}
