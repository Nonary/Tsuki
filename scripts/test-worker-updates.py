"""Exercise signed worker releases in a private profile using an unchanged Tsuki build."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "sdk/modules"))
from publish import publish

UI = "client.worker.launcher-ui"
WINDOWS = sys.platform == "win32"


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def check(args, tmp):
    exe = args.backend.resolve()
    binaries = [exe]
    if (exe.parent / "streaming-runtime").exists():
        binaries.append(exe.parent / "streaming-runtime")
    if args.qt and WINDOWS:
        # The AppContainer companion resolves the UI beside its own executable.
        # Keep the deployed DLLs, platform plugin and QML imports together.
        launcher = args.qt.resolve() / "Tsuki.exe"
        if launcher.parent != exe.parent / "UI":
            raise ValueError("use the packaged UI directory beside the backend")
        companion = exe.parent / "tsuki-ui-backend.exe"
        if digest(companion) != digest(exe):
            raise ValueError("the UI companion must match the tested backend")
        binaries.extend([launcher, companion])
    elif args.qt:
        launcher = tmp / "tsuki-launcher"
        shutil.copy2(args.qt / launcher.name, launcher)
        shutil.copytree(args.qt / "core-plugins", tmp / "core-plugins")
        # The backend must discover the same UI binding as the launcher.
        if (exe.parent / "streaming-runtime").exists():
            raise ValueError("use a regular backend with --qt")
        shutil.copy2(exe, tmp / "tsuki")
        exe = tmp / "tsuki"
        binaries[0] = exe
        binaries.append(launcher)
    original = [digest(p) for p in binaries]

    env = dict(os.environ, HOME=str(tmp), XDG_CONFIG_HOME=str(tmp / "cfg"),
               XDG_DATA_HOME=str(tmp / "data"), STREAMING_CORE_SANDBOX="on",
               SDL_VIDEODRIVER="dummy", SDL_RENDER_DRIVER="software", SDL_AUDIODRIVER="dummy",
               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
               QT_FORCE_STDERR_LOGGING="1", QT_LOGGING_RULES="default.info=true;default.warning=true")
    if WINDOWS:
        env.update(LOCALAPPDATA=str(tmp), APPDATA=str(tmp))
        # Keep developer toolchains from hiding missing package dependencies.
        # The publisher runs under the original environment for OpenSSL.
        root = Path(os.environ["SystemRoot"])
        env["PATH"] = os.pathsep.join(map(str, [root / "System32", root]))
        env.pop("SDL_VIDEODRIVER")
        env.pop("SDL_RENDER_DRIVER")
    env.pop("STREAMING_MODULES", None)

    def run(*cmd, data=b""):
        result = subprocess.run(cmd, env=env, input=data, capture_output=True, timeout=90)
        assert result.returncode == 0, (cmd, result.returncode, result.stderr.decode(errors="replace"))
        return result

    def updater(*action):
        report = json.loads(run(exe, "modules", "updater", *action).stdout)
        return {m["id"]: m for m in report["modules"] if m["contract"] == "client-worker/3"}

    def active():
        result = run(exe, "plugins", "check-workers")
        versions = dict(line.split() for line in result.stdout.decode().splitlines())
        assert set(versions) == set(rows), result.stderr
        count = sum(v != "bundled" for v in versions.values())
        assert result.stderr.count(b"independent SDK User worker, no additional grants") == count
        return versions

    def layout():
        return run(exe, "plugins", "launcher-layout", data=b"launcher-ui/1\n").stdout

    def smoke(version):
        if args.qt:
            log = run(launcher, "--smoke-test").stderr
            for role in (b"launcher-ui", b"launcher-input"):
                assert b"core." + role + b" " + version + b": independent" in log, log

    rows = updater("status")
    assert rows and all(r["configured"] and not r.get("requires_native_mode") for r in rows.values())
    key = tmp / "publisher.pem"
    subprocess.run(["openssl", "genpkey", "-algorithm", "Ed25519", "-out", key], check=True)
    public = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "der"])
    config = tmp / "pins.json"
    config.write_text(json.dumps({n: dict(key=public[-32:].hex(), native=True, repository=str(tmp / n))
                                  for n in rows}))
    env["STREAMING_MODULES"] = str(config)
    bundled = dict.fromkeys(rows, "bundled")
    assert active() == bundled
    base = layout()
    assert base.startswith(b"STUI1") and len(base) == 40

    def issue(name, file, version):
        row = rows[name]
        publish(tmp / name, key, file, name, row["contract"], row["target"], version)

    files = {n: args.artifacts / (n + "--" + row["target"] + ".bin") for n, row in rows.items()}
    for name in sorted(rows):
        print("Package", name, rows[name]["contract"], rows[name]["target"], digest(files[name]),
              flush=True)
    # A valid signature over another role's package must still be rejected.
    issue(UI, files["client.worker.grayscale"], "2.0.0")
    assert updater("update", UI)[UI]["error"]
    assert layout() == base
    print("Refused a signed worker for another role before activation", flush=True)
    # Even if a publisher wraps the wrong executable in a valid header,
    # the sandbox must reject its OPEN and keep the built-in layout.
    mismatched = tmp / "mismatched.worker"
    wrong = files["client.worker.grayscale"].read_bytes().split(b"\n", 2)[2]
    mismatched.write_bytes(b"STCORE03\ncore.launcher-ui\n" + wrong)
    issue(UI, mismatched, "1.9.0")
    assert updater("update", UI)[UI]["changed"]
    assert active() == bundled and layout() == base
    assert updater("rollback", UI)[UI]["changed"]
    print("Refused mismatched OPEN and kept the bundled layout", flush=True)
    for name, file in files.items():
        issue(name, file, "2.0.0")
    assert all(r["available"] == "2.0.0" for r in updater("check").values())
    updater("policy", "install")
    selected = updater("tick")
    assert all(r["changed"] and r["can_rollback"] and not r["error"] for r in selected.values()), selected
    updated = dict.fromkeys(rows, "2.0.0")
    assert active() == updated
    # check-workers sends a typed request to each selected role before
    # reporting its version. Optionally run additional SDK effect tests in
    # separate processes against these exact temporary selections.
    for name in sorted(updated):
        print("PASS signed probe", name, updated[name], "independent SDK User worker", flush=True)
    for role, binary, test_name in args.verify_role:
        assert "client.worker." + role in updated
        result = run(Path(binary).resolve(), "--ignored", "--exact", test_name,
                     "--test-threads=1", "--nocapture")
        output = result.stdout + result.stderr
        marker = f"core.{role} 2.0.0: independent SDK User worker, no additional grants".encode()
        assert b"1 passed" in result.stdout and marker in result.stderr, output
        print(output.decode(errors="replace"), flush=True)
        print("PASS signed effect", role, test_name, flush=True)
    if not WINDOWS or args.dxgi:
        demo = run(exe, "demo-video", "--stats", "--decoder=software")
        for role in (b"video-decoder", b"dxgi-render" if WINDOWS else b"sdl-render", b"hud"):
            assert b"core." + role + b" 2.0.0: independent" in demo.stderr, demo.stderr
        print("Playback used updated decoder, renderer and HUD", flush=True)
    smoke(b"2.0.0")
    print(len(rows), "sandboxed worker contracts passed after scheduled install", flush=True)

    if args.alternate:
        issue(UI, args.alternate, "3.0.0")
        assert updater("update", UI)[UI]["changed"]
        assert active() == {**updated, UI: "3.0.0"}
        changed = layout()
        assert changed != base and sorted(changed[5:8]) == [0, 1, 2]
        assert updater("rollback", UI)[UI]["selected"] == "2.0.0"
        assert layout() == base and active() == updated
        assert updater("update", UI)[UI]["error"]
        print("Launcher section order", list(base[5:8]), "->", list(changed[5:8]), "->", list(layout()[5:8]))

    if args.qt:
        scene = "client.launcher.ui"
        pins = json.loads(config.read_text())
        pins[scene] = dict(key=public[-32:].hex(), native=True, repository=str(tmp / scene))
        config.write_text(json.dumps(pins))
        platform = rows[UI]["target"]
        publish(tmp / scene, key, args.artifacts / f"{scene}--{platform}.bin", scene,
                "launcher-ui/1", platform, "4.0.0")
        run(exe, "modules", "update", scene)
        log = run(launcher, "--smoke-test").stderr
        assert b"isolated external core.launcher-ui " in log and b"RGB32" in log, log
        recovery = run(launcher, "--smoke-test-bundled").stderr
        assert b"isolated external" not in recovery and b"independent SDK User worker" not in recovery, recovery
        run(exe, "modules", "rollback", scene)
        assert b"isolated external" not in run(launcher, "--smoke-test").stderr
        print("Signed Qt scene rendered offscreen in isolation and rolled back", flush=True)

    # Damage a selected image only in this private profile. The runtime
    # must verify bytes again and keep all unrelated roles selected.
    bad = "client.worker.grayscale"
    blob, = (config.with_suffix(".installed") / bad).rglob(digest(files[bad]) + ".*")
    blob.write_bytes(b"invalid")
    assert active() == {**updated, bad: "bundled"}
    assert updater("status")[bad]["error"]
    for name in rows:
        state = updater("rollback", name)
        assert [n for n, row in state.items() if row["changed"]] == [name]
        assert state[name]["selected"] == rows[name]["bundled"]
    assert active() == bundled
    assert all(r["error"] and not r["changed"] for r in updater("update").values())
    assert active() == bundled
    assert original == [digest(p) for p in binaries]
    print("Rollback, replay rejection, corruption fallback and executable hashes passed")
    for binary, sha in zip(binaries, original):
        print(binary.name, sha)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("artifacts", type=Path)
    parser.add_argument("--qt", type=Path, help="Linux Qt build directory or packaged Windows UI directory")
    parser.add_argument("--dxgi", action="store_true", help="also run video playback on a Windows desktop")
    parser.add_argument("--alternate", type=Path, help="launcher worker with a changed section order")
    parser.add_argument("--verify-role", nargs=3, action="append", default=[],
                        metavar=("ROLE", "TEST_BINARY", "EXACT_TEST"),
                        help="also run one ignored SDK Rust test against a signed role, repeatable")
    if not __debug__:
        parser.error("Python assertions are required")
    with tempfile.TemporaryDirectory() as directory:
        check(parser.parse_args(), Path(directory))
