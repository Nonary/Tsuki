"""Exercise a disposable, installed baseline and an independently signed successor."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def digest(path):
    with path.open('rb') as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def exercise(root, feed, profile):
    win = os.name == "nt"
    cli = root / ("tsuki.exe" if win else "tsuki")
    gui = root / ("UI/Tsuki.exe" if win else "launch")
    if win and not (root / "portable.dat").is_file():
        raise RuntimeError("Use a disposable portable Windows install")
    env = dict(os.environ, HOME=str(profile), XDG_STATE_HOME=str(profile / "state"),
               XDG_CONFIG_HOME=str(profile / "config"), XDG_DATA_HOME=str(profile / "data"),
               XDG_RUNTIME_DIR=str(profile), XDG_CACHE_HOME=str(profile / "cache"),
               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", STREAMING_CORE_SANDBOX="on")
    for key in ("STREAMING_LAUNCH_V1", "STREAMING_MODULES", "DISPLAY", "WAYLAND_DISPLAY",
                "DBUS_SESSION_BUS_ADDRESS"):
        env.pop(key, None)

    def run(*args, expected=True):
        result = subprocess.run(args, env=env, cwd=profile, capture_output=True, timeout=120)
        if (result.returncode == 0) != expected:
            raise RuntimeError(f"{args} returned {result.returncode}: {result.stderr[-1200:]!r}")
        return result.stdout

    def status():
        return json.loads(run(cli, "generation", "status"))

    def installed():
        return {str(f.relative_to(root)): digest(f) for f in root.rglob("*")
                if f.is_file() and f.relative_to(root).parts[0] != "data"}

    frozen = installed()
    before = status()
    old = before["active"]
    run(cli, "fixture")
    run(gui, "--smoke-test")
    proposal = json.loads(run(cli, "generation", "check", feed))
    assert proposal["available"] and status() == before
    run(cli, "generation", "update", feed)
    pending = status()
    assert pending["active"] == old and pending["pending"] == proposal["offer"]
    run(gui, "--smoke-test")
    after = status()
    assert after["pending"] is None and after["active"] == proposal["offer"]
    assert after["previous"] == old
    assert b"memory sink accepted" in run(cli, "fixture")
    run(cli, "plugins", "check-media")
    run(cli, "plugins", "check-pacing", "--require-timing-proposals")
    run(gui, "--test-plugin-settings")
    if not win:
        workers = run(cli, "plugins", "check-workers")
        assert b"client.worker.launcher-ui" in workers
    run(cli, "generation", "stage", feed, expected=False)
    assert status() == after
    run(cli, "generation", "rollback")
    run(gui, "--smoke-test")
    restored = status()
    assert restored["active"] == old and restored["floor"] == after["floor"]
    run(cli, "generation", "stage", feed, expected=False)
    assert installed() == frozen
    print(json.dumps(dict(before=old, activated=after["active"], reverted=restored["active"],
                          unchanged_files=len(frozen), bootstrap_sha256=digest(gui),
                          replay_rejected=True, sandbox=True), indent=2))


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Assertions must be enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("feed", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        exercise(args.baseline.resolve(), args.feed.resolve(), Path(temp))
