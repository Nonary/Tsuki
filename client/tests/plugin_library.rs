//! Exercise the actual backend process. Each call starts from persisted state,
//! with no launcher, developer checkout, or live GameStream host required.
extern crate streaming_abi as _;
use serde_json::Value;
use std::{
    fs, io,
    net::TcpListener,
    path::{Path, PathBuf},
    process::{Command, Output},
};
use streaming_sdk::Endpoint;
use tempfile::TempDir;

const BIN: &str = env!("CARGO_BIN_EXE_tsuki");
const COLLECTION: &str = "streaming:collection";
const FILTER: &str = "tsuki.shadow-lift";

#[test]
fn embedded_abi_exposes_only_client_services() {
    let mut bridge = Endpoint::open("bridge", b"{}").unwrap();
    let domains: Vec<String> = bridge.call_json_empty("domains").unwrap();
    let linked = |name| domains.iter().any(|domain| domain == name);
    assert!(linked("client") && linked("viewer") && linked("managers"));
    assert!(!linked("capture") && !linked("network") && !linked("packages"));
    let table = String::from_utf8(bridge.call("catalog", b"managers").unwrap()).unwrap();
    assert!(table.lines().any(|row| row.starts_with("@share.viewer\t")));
    assert!(!table.lines().any(|row| row.starts_with("@share.manager\t")));
}

fn scratch() -> TempDir {
    private_dir().tempdir().unwrap()
}

// Temp space may be a different filesystem. Keep portable copies next to
// Cargo's executable on Unix so stage_backend can link without a writer.
fn package_dir() -> TempDir {
    #[cfg(unix)]
    if let Ok(dir) = private_dir().tempdir_in(Path::new(BIN).parent().unwrap()) {
        return dir;
    }
    scratch()
}

fn private_dir() -> tempfile::Builder<'static, 'static> {
    let mut builder = tempfile::Builder::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        builder.permissions(fs::Permissions::from_mode(0o700));
    }
    builder.prefix("streaming-library-");
    builder
}

// Each portable test needs a different executable path, never different
// executable bytes. A hard link avoids opening a writer that another
// concurrent fork can briefly inherit and cause ETXTBSY on Linux.
fn stage_backend(path: &Path) {
    #[cfg(unix)]
    if fs::hard_link(BIN, path).is_ok() {
        return;
    }
    // The temporary directory can be on a different filesystem.
    fs::copy(BIN, path).unwrap();
}

struct Cli {
    home: TempDir,
    exe: PathBuf,
    ca: Option<PathBuf>,
}

impl Cli {
    fn fresh() -> Self {
        Self {
            home: scratch(),
            exe: BIN.into(),
            ca: None,
        }
    }

    fn command(&self) -> Command {
        let mut c = Command::new(&self.exe);
        let home = self.home.path();
        c.current_dir(home)
            .env("HOME", home)
            .env("LOCALAPPDATA", home.join("local"))
            .env("XDG_CONFIG_HOME", home.join("config"))
            .env("XDG_DATA_HOME", home.join("data"));
        if let Some(ca) = &self.ca {
            c.env("SSL_CERT_FILE", ca);
        }
        c
    }

    fn update_command(&self, args: &[&str]) -> Value {
        let out = self
            .command()
            .env_remove("STREAMING_MODULES")
            .env_remove("STREAMING_MODULAR_CLIENT")
            .env("STREAMING_CORE_SANDBOX", "on")
            .args(args)
            .output()
            .unwrap();
        assert!(out.status.success(), "{out:?}");
        serde_json::from_slice(&out.stdout).unwrap()
    }

    fn manage(&self, args: &[&str], ok: bool) -> Value {
        let out = self
            .command()
            .args(["plugins", "manage"])
            .args(args)
            .output()
            .unwrap();
        let diagnostic = String::from_utf8_lossy(&out.stderr);
        assert!(
            out.status.success(),
            "{args:?}: {}: {diagnostic}",
            out.status
        );
        let text = String::from_utf8(out.stdout).unwrap();
        let mut events: Vec<Value> = text
            .lines()
            .map(|line| {
                serde_json::from_str(line).unwrap_or_else(|e| panic!("{args:?}: {e}: {line}"))
            })
            .collect();
        let result = events.pop().expect("missing terminal result");
        for progress in events {
            assert!(
                progress.get("ok").is_none(),
                "multiple terminal records: {args:?}"
            );
            assert!(matches!(
                progress["phase"].as_str(),
                Some("downloading" | "verifying" | "installing" | "synchronizing" | "saving")
            ));
            if let Some(v) = progress.get("percent") {
                assert!(v.as_i64().is_some_and(|p| (0..=100).contains(&p)));
            }
        }
        assert_eq!(result["ok"], ok, "{args:?}: {result} ({diagnostic})");
        assert!(result["code"].as_str().is_some_and(|s| !s.is_empty()));
        assert!(result["message"].is_string());
        result
    }

    fn state_after(&self, args: &[&str]) -> Value {
        let mut result = self.manage(args, true);
        let state = result["state"].take();
        for name in ["installed", "available", "repositories", "providers"] {
            assert!(
                state[name].is_array(),
                "missing {name} in response to {args:?}"
            );
        }
        state
    }

    fn state(&self) -> Value {
        self.state_after(&["state"])
    }

    fn data_root(&self) -> PathBuf {
        let home = self.home.path();
        if cfg!(windows) {
            home.join("local")
        } else if cfg!(target_os = "macos") {
            home.join("Library/Application Support")
        } else {
            home.join("data")
        }
    }

    fn store_path(&self) -> PathBuf {
        self.data_root().join("tsuki/plugins/state.json")
    }

    // Exercise the selected stages without needing a paired PC or a display.
    fn grayscale_output(&self, enabled: Option<&str>) -> String {
        let out = self
            .command()
            .env("SDL_VIDEODRIVER", "dummy")
            .env("SDL_AUDIODRIVER", "dummy")
            .arg("video-fixture")
            .arg(
                Path::new(env!("CARGO_MANIFEST_DIR"))
                    .join("../sdk/runtime/assets/sweep-720p.h264au"),
            )
            .args([
                "--managed-plugins",
                "--grayscale",
                "--profile=h264",
                "--mode=1280x720x60",
                "--decoder=software",
            ])
            .output()
            .unwrap();
        let log = String::from_utf8(out.stdout).unwrap();
        assert!(
            out.status.success(),
            "{log} {}",
            String::from_utf8_lossy(&out.stderr)
        );
        assert!(log.contains("decoded 60, submitted 60"), "{log}");
        let selected: Vec<_> = log
            .lines()
            .filter_map(|line| line.strip_prefix("[post-process] verified "))
            .collect();
        assert_eq!(selected, enabled.into_iter().collect::<Vec<_>>());
        log.lines()
            .find_map(|line| line.strip_prefix("renderer input YUV420P SHA-256: "))
            .expect("missing renderer digest")
            .to_owned()
    }

    fn stream(&self, endpoint: &str, extra: &[&str]) -> String {
        let Output { status, stderr, .. } = self
            .command()
            .args(["stream", endpoint, "1", "--managed-plugins"])
            .args(extra)
            .output()
            .unwrap();
        assert!(!status.success(), "test stream has no real host");
        String::from_utf8(stderr).unwrap()
    }
}

fn rows<'a>(state: &'a Value, name: &str) -> &'a [Value] {
    state[name].as_array().unwrap()
}
fn item<'a>(state: &'a Value, list: &str, id: &str) -> &'a Value {
    rows(state, list)
        .iter()
        .find(|v| v["id"] == id)
        .unwrap_or_else(|| panic!("missing {id} in {list}"))
}
fn install_filter(c: &Cli) -> Value {
    c.state_after(&["install", COLLECTION, FILTER])
}

#[test]
fn tsuki_and_a_plugin_only_manager_share_a_profile_and_revision_checks() {
    // The library call has no player, launcher, process registration or SDL.
    // Use the same profile as the staged Tsuki process and no native bindings.
    let c = Cli::fresh();
    let bundle = scratch();
    let installed = install_filter(&c);
    let config = serde_json::json!({
        "kind": "client",
        "id": "tsuki",
        "version": env!("CARGO_PKG_VERSION"),
        "private_data": c.data_root(),
        "bundled_plugins": bundle.path(),
    });
    let mut manager = Endpoint::open("managers", config.to_string().as_bytes()).unwrap();
    let mut request = |args: &[&str]| {
        manager
            .call_json::<Value>("request", &args)
            .map(|mut reply| reply["state"].take())
    };
    let state = request(&["state"]).unwrap();
    assert!(rows(&state, "providers").is_empty());
    assert_eq!(
        item(&state, "installed", FILTER),
        item(&installed, "installed", FILTER)
    );
    let enabled = request(&["enable", FILTER]).unwrap();
    let page_revision = page(&enabled, FILTER)["revision"].as_str().unwrap();
    let edit = r#"{"strength":21}"#;
    request(&["save-settings", FILTER, page_revision, edit]).unwrap();

    let viewed = c.state();
    let plugin = item(&viewed, "installed", FILTER);
    assert_eq!(plugin["enabled"], true);
    assert_eq!(plugin["config"]["strength"], 21);
    let old = page(&viewed, FILTER)["revision"].as_str().unwrap();
    c.state_after(&["configure", FILTER, r#"{"strength":42}"#]);
    let stale = request(&["save-settings", FILTER, old, edit]).unwrap_err();
    assert!(stale.message.starts_with("stale_settings:"), "{stale}");
    let latest = request(&["state"]).unwrap();
    assert_eq!(item(&latest, "installed", FILTER)["config"]["strength"], 42);
    request(&["disable", FILTER]).unwrap();
    request(&["uninstall", FILTER]).unwrap();
    assert!(rows(&c.state(), "installed").is_empty());
}

#[test]
fn official_library_lifecycle_survives_independent_cli_launches() {
    let c = Cli::fresh();
    let fresh = c.state();
    assert!(rows(&fresh, "installed").is_empty());
    let official = rows(&fresh, "repositories")
        .iter()
        .find(|r| r["address"] == COLLECTION)
        .unwrap();
    assert_eq!(official["official"], true);
    assert_eq!(
        item(&fresh, "available", FILTER)["contract"],
        "post-process/luma-lut/1"
    );
    assert_eq!(
        item(&fresh, "providers", "core.grayscale")["version"],
        Endpoint::open("viewer", b"{}")
            .unwrap()
            .call_json_empty::<String>("runtime.version")
            .unwrap()
    );

    let installed = install_filter(&c);
    let row = item(&installed, "installed", FILTER);
    assert_eq!(row["enabled"], false);
    assert_eq!(row["packageStatus"], "verified");
    assert_eq!(row["config"]["strength"], 70);
    assert!(
        !rows(&installed, "available")
            .iter()
            .any(|p| p["id"] == FILTER)
    );

    c.state_after(&["enable", FILTER]);
    c.state_after(&["configure", FILTER, r#"{"strength":23}"#]);
    assert_eq!(
        c.manage(&["configure", FILTER, r#"{"strength":101}"#], false)["code"],
        "bad_config"
    );
    let restarted = c.state();
    let row = item(&restarted, "installed", FILTER);
    assert_eq!(row["config"]["strength"], 23);
    assert_eq!(row["enabled"], true);

    // The signed table now composes with grayscale. Disabling just the
    // table must change the frames that reach the renderer.
    let stacked = c.grayscale_output(Some(FILTER));
    c.state_after(&["disable", FILTER]);
    assert_ne!(stacked, c.grayscale_output(None));
    assert_eq!(
        item(&c.state(), "installed", FILTER)["config"]["strength"],
        23
    );

    let removed = c.state_after(&["uninstall", FILTER]);
    assert!(rows(&removed, "installed").is_empty());
    assert_eq!(item(&c.state(), "available", FILTER)["repo"], COLLECTION);
    assert_eq!(
        item(&install_filter(&c), "installed", FILTER)["config"]["strength"],
        70
    );
}

fn page<'a>(state: &'a Value, id: &str) -> &'a Value {
    assert_eq!(state["settings"]["contract"], "plugin-settings/1");
    item(&state["settings"], "pages", id)
}

#[test]
fn settings_survive_ui_swaps_and_reject_cross_owner_or_stale_writes() {
    use serde_json::json;
    let mut c = Cli::fresh();
    let package = package_dir();
    c.exe = package.path().join(Path::new(BIN).file_name().unwrap());
    stage_backend(&c.exe);
    fs::write(package.path().join("portable.dat"), "").unwrap();
    let root = package.path().join("core-plugins");
    let scenes = if cfg!(windows) {
        package.path().join("UI/core-plugins")
    } else {
        root.clone()
    };
    fs::create_dir_all(&root).unwrap();
    fs::create_dir_all(&scenes).unwrap();
    let bind_ui = |id: &str| {
        let binding = json!({"id":id,"contract":"launcher-ui/1","name":"Example",
            "settings":[{"key":"compact","label":"Compact","kind":"boolean","default":false}]});
        fs::write(scenes.join(format!("{id}.rcc")), b"metadata only").unwrap();
        fs::write(scenes.join("launcher-ui.json"), binding.to_string()).unwrap();
    };
    let gray = "core.grayscale";
    let ui = "core.launcher-ui.first";
    bind_ui(ui);
    let original = install_filter(&c);
    let signed = page(&original, FILTER);
    assert_eq!(signed["config"], json!({"strength":70}));
    assert_ne!(
        signed["revision"],
        item(&original, "installed", FILTER)["revision"]
    );
    let token = |p: &Value| p["revision"].as_str().unwrap().to_string();
    let saved = c.state_after(&[
        "save-settings",
        FILTER,
        &token(signed),
        r#"{"strength":27}"#,
    ]);
    assert_eq!(item(&saved, "installed", FILTER)["enabled"], false);
    assert_eq!(page(&saved, FILTER)["overridden"], json!(["strength"]));
    let signed_bytes = package.path().join("data/plugins/state.json");
    let prefs_path = signed_bytes.with_file_name("core-settings-v1.json");
    let before = fs::read(&signed_bytes).unwrap();
    let edit = token(page(&original, gray));
    let pinned = c.state_after(&["save-settings", gray, &edit, r#"{"strength":100}"#]);
    assert_eq!(
        page(&pinned, gray)["config"],
        page(&original, gray)["config"]
    );
    assert_ne!(page(&pinned, gray)["revision"], edit);
    let next = token(page(&pinned, gray));
    c.state_after(&["save-settings", gray, &next, r#"{"strength":63}"#]);
    c.state_after(&[
        "save-settings",
        ui,
        &token(page(&original, ui)),
        r#"{"compact":true}"#,
    ]);
    assert_eq!(fs::read(&signed_bytes).unwrap(), before);
    let before_prefs = fs::read(&prefs_path).unwrap();
    bind_ui("core.launcher-ui.second");
    let swapped = c.state();
    assert_eq!(
        page(&swapped, "core.launcher-ui.second")["config"]["compact"],
        false
    );
    assert_eq!(page(&swapped, gray)["config"]["strength"], 63);
    assert_eq!(page(&swapped, FILTER), page(&saved, FILTER));
    let old_ui = token(page(&original, ui));
    let new_gray = token(page(&swapped, gray));
    for (owner, rev) in [
        (ui, old_ui),
        (FILTER, token(signed)),
        (gray, edit),
        (FILTER, new_gray.clone()),
    ] {
        assert_eq!(
            c.manage(&["save-settings", owner, &rev, "{}"], false)["code"],
            "stale_settings"
        );
    }
    for cfg in [
        r#"{"strength":101}"#,
        r#"{"strength":false}"#,
        r#"{"strength":20,"strength":30}"#,
        r#"{"compact":true}"#,
        "null",
        "{}{}",
    ] {
        assert_eq!(
            c.manage(&["save-settings", gray, &new_gray, cfg], false)["code"],
            "bad_config"
        );
    }
    assert_eq!(fs::read(&prefs_path).unwrap(), before_prefs);
    assert_eq!(fs::read(&signed_bytes).unwrap(), before);
    bind_ui(ui);
    assert_eq!(page(&c.state(), ui)["config"]["compact"], true);
    let restored = c.state_after(&["save-settings", gray, &new_gray, "{}"]);
    assert_eq!(page(&restored, gray), page(&original, gray));
    c.state_after(&["uninstall", FILTER]);
    assert_eq!(
        c.manage(
            &["save-settings", FILTER, &token(page(&saved, FILTER)), "{}"],
            false
        )["code"],
        "stale_settings"
    );
}

#[test]
fn portable_protocol_settings_require_a_valid_package_and_survive_replacement() {
    use serde_json::json;
    let mut c = Cli::fresh();
    let package = package_dir();
    c.exe = package.path().join(Path::new(BIN).file_name().unwrap());
    stage_backend(&c.exe);
    fs::write(package.path().join("portable.dat"), "").unwrap();
    let dir = package.path().join("core-plugins");
    fs::create_dir(&dir).unwrap();
    let id = "core.client-protocol.example";
    let absent = |state: &Value| {
        assert!(rows(state, "providers").iter().all(|p| p["id"] != id));
        assert!(
            rows(&state["settings"], "pages")
                .iter()
                .all(|p| p["id"] != id)
        );
        assert_eq!(
            item(state, "providers", "core.common-c")["contract"],
            "transport/1"
        );
    };
    let artifact = dir.join(format!("{id}.json"));
    let data = json!({"query":[{"on":"launch","field":"sampleMode","setting":"enabled"}]});
    fs::write(&artifact, data.to_string()).unwrap();
    // An unselected file cannot publish settings or replace the linked transport.
    absent(&c.state());
    let binding = json!({
        "id": id, "name": "Example", "contract": "client-protocol/1",
        "settings": [{"key":"enabled","kind":"boolean","label":"Sample mode","default":false}]
    });
    fs::write(dir.join("client-protocol.json"), binding.to_string()).unwrap();
    let state = c.state();
    assert_eq!(item(&state, "providers", id)["packaged"], true);
    let initial = page(&state, id);
    assert_eq!(initial["contract"], "client-protocol/1");
    assert_eq!(initial["config"]["enabled"], false);
    let saved = c.state_after(&[
        "save-settings",
        id,
        initial["revision"].as_str().unwrap(),
        r#"{"enabled":true}"#,
    ]);
    assert_eq!(page(&saved, id)["config"]["enabled"], true);
    let saved_rev = page(&saved, id)["revision"].as_str().unwrap();
    fs::write(&artifact, b"{").unwrap();
    absent(&c.state());
    assert_eq!(
        c.manage(&["save-settings", id, saved_rev, "{}"], false)["code"],
        "stale_settings"
    );
    fs::write(&artifact, data.to_string()).unwrap();
    assert_eq!(page(&c.state(), id), page(&saved, id));
}

#[test]
fn only_plugins_that_want_the_same_thing_need_a_choice() {
    use serde_json::json;
    let mut c = Cli::fresh();
    let package = package_dir();
    c.exe = package.path().join(Path::new(BIN).file_name().unwrap());
    stage_backend(&c.exe);
    fs::write(package.path().join("portable.dat"), "").unwrap();
    let dir = package.path().join("core-plugins");
    fs::create_dir(&dir).unwrap();
    let add = |slot: &str, name: &str, version: &str, more: Value| {
        let id = format!("core.{slot}.{name}");
        fs::write(
            dir.join(format!("{id}{}", std::env::consts::DLL_SUFFIX)),
            "x",
        )
        .unwrap();
        let mut binding =
            json!({"id": id, "name": name, "version": version, "contract": format!("{slot}/1")});
        binding
            .as_object_mut()
            .unwrap()
            .extend(more.as_object().unwrap().clone());
        fs::write(dir.join(format!("{slot}.{name}.json")), binding.to_string()).unwrap();
        id
    };
    let choices = |c: &Cli| c.state()["choices"].as_array().unwrap().clone();
    // Any number of overlays, a zoom, a split screen and a key: no question.
    add("video-draw", "menu", "1.0.0", json!({}));
    add("video-draw", "cursor", "1.0.0", json!({}));
    let zoom = add(
        "video-draw",
        "zoom",
        "1.0.0",
        json!({"source": "https://github.com/example/zoom", "claims": ["picture.view"]}),
    );
    add(
        "video-draw",
        "split",
        "1.0.0",
        json!({"claims": ["picture.place"]}),
    );
    add(
        "desktop-input",
        "menu",
        "1.0.0",
        json!({"claims": ["input.key.F8"]}),
    );
    add("desktop-input", "watch", "1.0.0", json!({"claims": []}));
    assert_eq!(choices(&c), Vec::<Value>::new());

    // A second zoom clashes with the first over that alone.
    let lens = add(
        "video-draw",
        "lens",
        "1.0.0",
        json!({"claims": ["picture.view"]}),
    );
    let asked = choices(&c);
    assert_eq!(asked.len(), 1);
    assert_eq!(asked[0]["claim"], "picture.view");
    assert_eq!(asked[0]["needed"], true);
    assert_eq!(asked[0]["active"], json!([]));
    assert_eq!(
        asked[0]["options"],
        json!([{"id": lens, "runs": [lens]}, {"id": zoom, "runs": [zoom]}])
    );
    // Only an answer to that question is accepted.
    for (claim, pick, code) in [
        ("picture.view", "core.video-draw.menu", "stale_settings"),
        ("picture.effect", zoom.as_str(), "stale_settings"),
        ("picture.view", "../zoom", "invalid_request"),
    ] {
        assert_eq!(c.manage(&["choose", claim, pick], false)["code"], code);
    }
    let answered = c.state_after(&["choose", "picture.view", &zoom]);
    assert_eq!(answered["choices"], json!(choices(&c)));
    assert_eq!(answered["choices"][0]["needed"], false);
    assert_eq!(answered["choices"][0]["active"], json!([zoom]));

    // An update of the new one that supports the old one ends the question,
    // whatever the user picked. The old one stays as it is.
    add(
        "video-draw",
        "lens",
        "1.1.0",
        json!({"claims": ["picture.view"], "supports": {(zoom.clone()): ">=1.0, <2"}}),
    );
    assert_eq!(choices(&c), Vec::<Value>::new());
    // The updated lens yields this one claim only to compatible zoom versions.
    add(
        "video-draw",
        "lens",
        "1.2.0",
        json!({
            "claims": ["picture.view"],
            "optionalDependencies": {"https://github.com/example/zoom": ">=1.0, <2"},
            "yieldTo": {"picture.view": "https://github.com/example/zoom"}
        }),
    );
    assert_eq!(choices(&c), Vec::<Value>::new());
    // The old one moves past the versions it was made for. The answer from
    // before still holds.
    add(
        "video-draw",
        "zoom",
        "2.0.0",
        json!({"source": "https://github.com/example/zoom", "claims": ["picture.view"]}),
    );
    assert_eq!(choices(&c)[0]["needed"], false);
    assert_eq!(choices(&c)[0]["active"], json!([zoom]));
}

#[test]
fn settings_follow_the_selected_binding_and_require_explicit_schema_repair() {
    use serde_json::json;
    let mut c = Cli::fresh();
    let package = package_dir();
    c.exe = package.path().join(Path::new(BIN).file_name().unwrap());
    stage_backend(&c.exe);
    let dir = package.path().join("core-plugins");
    fs::create_dir(&dir).unwrap();
    let provider = "core.video-filter.test";
    let binding = dir.join("video-filter.json");
    let artifact = dir.join(format!("{provider}.{}", std::env::consts::DLL_EXTENSION));
    let schema = |max| {
        json!({"id":provider,"contract":"video-filter/1","name":"Filter",
        "settings":[{"key":"offset","kind":"integer","label":"Offset","min":0,"max":max,"default":1}]}).to_string()
    };
    fs::write(&binding, schema(25)).unwrap();
    fs::write(&artifact, b"inventory must not load this").unwrap();
    let initial = c.state();
    let token = page(&initial, provider)["revision"].as_str().unwrap();
    let saved = c.state_after(&["save-settings", provider, token, r#"{"offset":21}"#]);
    let old = page(&saved, provider)["revision"].as_str().unwrap();
    assert!(!c.store_path().exists());
    fs::write(&binding, schema(10)).unwrap();
    let changed = c.state();
    let current = page(&changed, provider);
    assert_eq!(current["invalid"], true);
    assert_eq!(current["config"], json!({"offset":1}));
    assert_eq!(current["overridden"], json!([]));
    assert_eq!(
        c.manage(&["save-settings", provider, old, "{}"], false)["code"],
        "stale_settings"
    );
    let reset = c.state_after(&[
        "save-settings",
        provider,
        current["revision"].as_str().unwrap(),
        "{}",
    ]);
    assert_eq!(page(&reset, provider)["invalid"], false);
    fs::write(&binding, schema(-1)).unwrap();
    let other = c.state();
    assert!(
        !rows(&other["settings"], "pages")
            .iter()
            .any(|p| p["id"] == provider)
    );
    assert!(page(&other, "core.grayscale")["settings"].is_array());
}

#[test]
fn portable_backend_and_enabled_package_move_together() {
    let workspace = package_dir();
    let original = workspace.path().join("Original Package");
    let moved = workspace.path().join("Relocated Package");
    let name = Path::new(BIN).file_name().unwrap();
    let mut dir = fs::DirBuilder::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        dir.mode(0o700);
    }
    dir.recursive(false).create(&original).unwrap();
    stage_backend(&original.join(name));
    fs::write(original.join("portable.dat"), "").unwrap();
    let mut c = Cli::fresh();
    c.exe = original.join(name);
    install_filter(&c);
    c.state_after(&["configure", FILTER, r#"{"strength":37}"#]);
    c.state_after(&["enable", FILTER]);
    assert!(original.join("data/plugins/state.json").is_file());
    assert!(!c.store_path().exists());
    drop(c);
    fs::rename(&original, &moved).unwrap();

    // Different cwd AND different per-user roots; neither may explain the result.
    let mut c = Cli::fresh();
    c.exe = moved.join(name);
    assert_eq!(c.update_command(&["plugins", "auto-update"])["updated"], 0);
    assert_eq!(
        c.update_command(&["modules", "updater", "status"])["mode"],
        "install"
    );
    let after_move = c.state();
    let row = item(&after_move, "installed", FILTER);
    assert_eq!(row["enabled"], true);
    assert_eq!(row["config"]["strength"], 37);
    assert_eq!(row["packageStatus"], "verified");
    c.grayscale_output(Some(FILTER));
    c.state_after(&["disable", FILTER]);
    c.state_after(&["uninstall", FILTER]);
    assert!(!original.exists());
    assert!(!c.store_path().exists());
}

#[cfg(unix)]
#[path = "support/test_pair.rs"]
mod test_pair;

#[test]
fn altered_digest_or_signature_stops_real_stream_before_network() {
    let c = Cli::fresh();
    install_filter(&c);
    c.state_after(&["enable", FILTER]);
    let path = c.store_path();
    let saved = fs::read(&path).unwrap();
    let host = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = host.local_addr().unwrap();
    host.set_nonblocking(true).unwrap();
    #[cfg(unix)]
    test_pair::install(c.home.path(), addr);

    for field in ["/manifest/sha256", "/signature"] {
        let mut damaged: Value = serde_json::from_slice(&saved).unwrap();
        let value = damaged["installed"][FILTER].pointer_mut(field).unwrap();
        let mut hex = value.as_str().unwrap().to_owned();
        hex.replace_range(..1, if hex.starts_with('0') { "1" } else { "0" });
        *value = Value::String(hex);
        fs::write(&path, serde_json::to_vec(&damaged).unwrap()).unwrap();
        let diagnostic = c.stream(&addr.to_string(), &[]);
        assert!(
            diagnostic.contains("could not be verified"),
            "{field}: {diagnostic}"
        );
        assert_eq!(
            host.accept().unwrap_err().kind(),
            io::ErrorKind::WouldBlock,
            "stream connected with a corrupt {field}"
        );
        assert_eq!(
            item(&c.state(), "installed", FILTER)["packageStatus"],
            "damaged"
        );
    }

    #[cfg(unix)]
    {
        // Positive control: this profile and endpoint really are sufficient to
        // reach the host once the unmodified enabled package is restored.
        fs::write(path, saved).unwrap();
        test_pair::assert_connects(c.command(), host);
    }
}

// Linux's platform verifier supports an isolated per-process CA via SSL_CERT_FILE.
// Never install a root in a developer's system keychain or turn TLS checks off.
#[cfg(target_os = "linux")]
#[path = "support/local_repository.rs"]
mod local_repository;

#[cfg(target_os = "linux")]
#[test]
fn trusted_https_update_is_atomic_and_installed_plugins_work_offline() {
    use local_repository::Repository;
    const ID: &str = "studio.dusk-contrast";
    let mut c = Cli::fresh();
    let server = Repository::start();
    c.manage(&["preview", &server.url], false); // TLS negative control: CA not yet trusted
    c.ca = Some(server.root.path().join("ca.pem"));
    let preview = c.manage(&["preview", &server.url], true);
    let source = &preview["preview"];
    let address = source["address"].as_str().unwrap();
    let fingerprint = source["fingerprint"].as_str().unwrap();
    assert_eq!(source["name"], "Lantern Studio");
    assert_eq!(fingerprint.len(), 64);
    assert_eq!(
        rows(&c.state(), "repositories").len(),
        1,
        "preview must not trust"
    );
    assert_eq!(
        c.manage(&["trust", address, &"0".repeat(64)], false)["code"],
        "key_changed"
    );
    let synced = c.state_after(&["trust", address, fingerprint]);
    assert_eq!(item(&synced, "available", ID)["repo"], address);
    c.state_after(&["install", address, ID]);
    c.state_after(&["enable", ID]);
    c.state_after(&["configure", ID, r#"{"strength":49}"#]);
    assert_eq!(
        c.manage(&["remove-repo", address], false)["code"],
        "repo_in_use"
    );

    fs::write(server.root.path().join("current"), "2").unwrap();
    let synced = c.state_after(&["refresh", address]);
    let prior = item(&synced, "installed", ID);
    assert_eq!(prior["version"], "1.0.0");
    assert_eq!(prior["enabled"], true);
    assert_eq!(prior["config"]["strength"], 49);
    assert_eq!(prior["updateAvailable"], true);
    let before_update = fs::read(c.store_path()).unwrap();
    fs::write(server.root.path().join("bad-signature"), "").unwrap();
    assert_eq!(c.manage(&["update", ID], false)["code"], "bad_signature");
    assert_eq!(
        fs::read(c.store_path()).unwrap(),
        before_update,
        "failed update committed changes"
    );
    assert_eq!(item(&c.state(), "installed", ID), prior);

    fs::remove_file(server.root.path().join("bad-signature")).unwrap();
    let updated = c.state_after(&["update", ID]);
    let row = item(&updated, "installed", ID);
    assert_eq!(row["version"], "1.1.0");
    assert_eq!(row["config"]["strength"], 49);
    assert_eq!(row["enabled"], true);
    assert_eq!(row["updateAvailable"], false);
    let journal = server.root.path().join("requests");
    let traffic = fs::read(&journal).unwrap();
    assert_eq!(item(&c.state(), "installed", ID), row);
    c.grayscale_output(Some(ID));
    assert_eq!(
        fs::read(&journal).unwrap(),
        traffic,
        "state or stream contacted the repository"
    );
    drop(server); // offline: HTTPS really is gone, not a mock transport result
    assert_eq!(c.manage(&["refresh", address], false)["code"], "offline");
    assert_eq!(item(&c.state(), "installed", ID), row);
    c.state_after(&["disable", ID]);
    c.state_after(&["uninstall", ID]);
    c.state_after(&["remove-repo", address]);
    assert_eq!(
        item(&install_filter(&c), "installed", FILTER)["packageStatus"],
        "verified"
    );
}

#[test]
#[cfg(any(windows, target_os = "linux"))]
fn stream_composes_a_signed_controller_map_with_the_builtin_face_swap() {
    use openssl::{pkey::PKey, sign::Signer};
    let cli = Cli::fresh();
    let home = cli.home.path();
    let key = PKey::generate_ed25519().unwrap();
    let module = b"streaming-module/1\ncontroller/face-map/1\nexample.swap\n\x01\x00\x03\x02";
    let signature = Signer::new_without_digest(&key)
        .unwrap()
        .sign_oneshot_to_vec(module)
        .unwrap();
    fs::write(home.join("publisher.pem"), key.public_key_to_pem().unwrap()).unwrap();
    fs::write(home.join("module.stream"), module).unwrap();
    fs::write(home.join("module.sig"), signature).unwrap();

    let endpoint = "127.0.0.1:9";
    let map = "--pad-map=.";
    let trust = "--plugin-key=publisher.pem";
    assert!(
        cli.stream(endpoint, &[map, trust])
            .contains("no authenticated pairing profile")
    );
    assert!(
        cli.stream(endpoint, &[map, trust, "--pad=1,0,0,0"])
            .contains("no authenticated pairing profile")
    );
    fs::write(home.join("module.stream"), &module[..module.len() - 1]).unwrap();
    assert!(
        cli.stream(endpoint, &[map, trust])
            .contains("could not be verified")
    );
}

#[test]
fn release_zip_is_reviewed_installed_disabled_and_verified_offline() {
    use std::io::Write;
    let c = Cli::fresh();
    let path = c.home.path().join("signed plugin.zip");
    let root =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../sdk/plugins/assets/plugin-collection");
    let make = |damage| {
        let mut zip = zip::ZipWriter::new(fs::File::create(&path).unwrap());
        let entries = fs::read_dir(root.join("artifacts"))
            .unwrap()
            .map(|f| f.unwrap().path());
        for file in std::iter::once(root.join("index.json")).chain(entries) {
            zip.start_file(
                file.strip_prefix(&root)
                    .unwrap()
                    .to_string_lossy()
                    .replace('\\', "/"),
                zip::write::SimpleFileOptions::default()
                    .compression_method(zip::CompressionMethod::Deflated),
            )
            .unwrap();
            let mut bytes = fs::read(&file).unwrap();
            if damage && file.extension().unwrap() == "sig" {
                bytes[0] ^= 1;
            }
            zip.write_all(&bytes).unwrap();
        }
        zip.finish().unwrap();
    };
    make(false);
    let file = path.to_str().unwrap();
    let preview = c.manage(&["preview", file, "zip"], true);
    let p = &preview["preview"];
    let pin = p["pin"].as_str().unwrap();
    assert!(p["items"].as_array().unwrap().len() > 1);
    assert!(rows(&c.state(), "installed").is_empty());
    let bad_pin = "a".repeat(64);
    assert_eq!(
        c.manage(&["install-release", file, "zip", &bad_pin, FILTER], false)["code"],
        "release_changed"
    );
    make(true);
    let args = ["install-release", file, "zip", pin, FILTER];
    assert_eq!(c.manage(&args, false)["code"], "bad_signature");
    assert_eq!(rows(&c.state(), "repositories").len(), 1);
    make(false);
    let installed = c.state_after(&args);
    assert_eq!(item(&installed, "installed", FILTER)["enabled"], false);
    assert_eq!(item(&installed, "installed", FILTER)["repo"], p["address"]);
    fs::remove_file(&path).unwrap();
    let second = p["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["id"] != FILTER)
        .unwrap()["id"]
        .as_str()
        .unwrap();
    let installed = c.state_after(&["install", p["address"].as_str().unwrap(), second]);
    assert_eq!(item(&installed, "installed", second)["enabled"], false);
    let enabled = c.state_after(&["enable", FILTER]);
    assert_eq!(
        item(&enabled, "installed", FILTER)["packageStatus"],
        "verified"
    );
}

#[cfg(target_os = "linux")]
#[test]
fn portable_automatic_updates_follow_the_folder_and_preserve_settings() {
    const ID: &str = "studio.dusk-contrast";
    let workspace = package_dir();
    let root = workspace.path().join("First");
    let moved = workspace.path().join("Second");
    fs::create_dir(&root).unwrap();
    stage_backend(&root.join("tsuki"));
    fs::write(root.join("portable.dat"), "").unwrap();
    let server = local_repository::Repository::start();
    let mut c = Cli::fresh();
    c.exe = root.join("tsuki");
    c.ca = Some(server.root.path().join("ca.pem"));
    let status = ["modules", "updater", "status"];
    let auto = ["plugins", "auto-update"];
    assert_eq!(c.update_command(&status)["mode"], "install");
    c.update_command(&["modules", "updater", "policy", "off"]);
    let preview = c.manage(&["preview", &server.url], true);
    let source = &preview["preview"];
    let address = source["address"].as_str().unwrap();
    let key = source["fingerprint"].as_str().unwrap();
    c.state_after(&["trust", address, key]);
    c.state_after(&["install", address, ID]);
    c.state_after(&["configure", ID, r#"{"strength":49}"#]);
    c.state_after(&["enable", ID]);
    fs::write(server.root.path().join("current"), "2").unwrap();
    fs::write(server.root.path().join("bad-signature"), "").unwrap();
    assert_eq!(c.update_command(&auto)["updated"], 0);
    assert_eq!(item(&c.state(), "installed", ID)["version"], "1.0.0");
    fs::remove_file(server.root.path().join("bad-signature")).unwrap();
    assert_eq!(c.update_command(&auto)["updated"], 1);
    assert!(!c.data_root().join("tsuki").exists());
    drop(c);
    drop(server);
    fs::rename(root, &moved).unwrap();
    let mut c = Cli::fresh();
    c.exe = moved.join("tsuki");
    assert_eq!(c.update_command(&auto)["updated"], 0);
    assert_eq!(c.update_command(&status)["mode"], "off");
    let state = c.state();
    let plugin = item(&state, "installed", ID);
    assert_eq!(plugin["version"], "1.1.0");
    assert_eq!(plugin["config"]["strength"], 49);
    assert_eq!(plugin["enabled"], true);
    assert_eq!(plugin["packageStatus"], "verified");
    assert!(!c.data_root().join("tsuki").exists());
}
