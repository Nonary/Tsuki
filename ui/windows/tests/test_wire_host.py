"""Run the trusted Qt launcher protocol with a synthetic, non-QML isolated peer."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

WINDOWS = sys.platform == "win32"


def test(root, args):
    # The supplied package is read-only input. Never rename, overwrite or
    # execute its UI. Use a private deployment with a synthetic peer only.
    ui = root / "UI"
    core = ui / "core-plugins"
    core.mkdir(parents=True)
    host = ui / ("host-wire.exe" if WINDOWS else "host-wire")
    shutil.copy2(args.host, host)
    (ui / "synthetic-wire.fixture").write_text("test-only disposable protocol package\n")
    files = [host]
    if WINDOWS:
        backend = root / "tsuki-ui-backend.exe"
        peer = ui / "Tsuki.exe"
        shutil.copy2(args.package / backend.name, backend)
        shutil.copy2(args.peer, peer)
        for library in args.package.glob("*.dll"):
            shutil.copy2(library, root / library.name)
        (ui / "platforms").mkdir()
        shutil.copy2(args.package / "UI/platforms/qoffscreen.dll", ui / "platforms/qoffscreen.dll")
        files.extend([backend, peer])
    owner = "core.launcher-ui.wire"
    binding = dict(id=owner, contract="launcher-ui/1", name="Synthetic protocol check", version="1.0.0",
                   privileges=dict(level="user", required=[], optional=[]))
    (core / "launcher-ui.json").write_text(json.dumps(binding))
    # The synthetic peer intentionally does not initialize Qt or interpret
    # this resource. The real package selector still needs a complete binding.
    (root / "Main.qml").write_text("import QtQuick\nWindow {}\n")
    (root / "wire.qrc").write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
    qmake = "qmake" if WINDOWS else "qmake6"
    tools = Path(subprocess.check_output([qmake, "-query", "QT_INSTALL_LIBEXECS"], text=True).strip())
    rcc = tools / ("rcc.exe" if WINDOWS else "rcc")
    subprocess.run([rcc, "--binary", root / "wire.qrc", "-o", core / (owner + ".rcc")], check=True)
    for file in files:
        print(file.name, hashlib.sha256(file.read_bytes()).hexdigest(), flush=True)
    private = root / "private"
    private.mkdir()
    env = {k: v for k, v in os.environ.items() if not k.startswith("STREAMING_")
           and k != "TSUKI_BRIDGE_FIXTURE"}
    env.update(HOME=str(private), APPDATA=str(private), LOCALAPPDATA=str(private),
               TMPDIR=str(private), TMP=str(private), TEMP=str(private),
               XDG_DATA_HOME=str(private / "data"), XDG_CACHE_HOME=str(private / "cache"),
               XDG_CONFIG_HOME=str(private / "cfg"), STREAMING_CORE_SANDBOX="on",
               QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1", QML_DISABLE_DISK_CACHE="1")
    if WINDOWS:
        env["PATH"] = os.pathsep.join((str(ui), str(root), env["PATH"]))
    result = subprocess.run([host], cwd=ui, env=env, capture_output=True, timeout=150)
    output = (result.stdout + result.stderr).decode(errors="replace")
    print(output, flush=True)
    for marker in ("isolated external " + owner, "PASS synthetic peer", "PASS unknown PC",
                   "PASS input frames", "PASS plugins projection", "PASS sceneSettings/1",
                   "PASS builtInSettings/1", "PASS connectivityResult/1",
                   "PASS malformed scan", "PASS scan yielded", "PASS stopScan", "PASS calibration stop",
                   "PASS selection/1", "PASS cancelPeerOperation", "PASS launcher.controllersChanged/1",
                   "PASS prompt-free 21000", "PASS worker exit", "PASS controllers", "PASS wake",
                   "PASS test-network", "PASS ui-library-v3", "PASS setDirect", "PASS restore-library",
                   "PASS forgetPc", "PASS pair cancelled", "PASS availability", "PASS setAutoDiscovery"):
        if result.returncode or marker not in output:
            raise RuntimeError((host.name, result.returncode, marker))
    # The previous host has exited. A new host must recover its INI without
    # reseeding anything, then serve the persisted settings to a fresh peer.
    result = subprocess.run([host, "--reopen"], cwd=ui, env=env, capture_output=True, timeout=45)
    output = (result.stdout + result.stderr).decode(errors="replace")
    print(output, flush=True)
    for marker in ("isolated external " + owner, "PASS full process restart"):
        if result.returncode or marker not in output:
            raise RuntimeError((host.name, "--reopen", result.returncode, marker))
    print("PASS", "AppContainer" if WINDOWS else "Bubblewrap",
          "synthetic peer, production framing and trusted approval. No QML worker or live PC.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path, help="host-wire built by wire_host.pro")
    if WINDOWS:
        parser.add_argument("--peer", type=Path, required=True, help="wire_peer.exe built from wire_peer.c")
        parser.add_argument("--package", type=Path, required=True, help="read-only test package root with UI/")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        test(Path(directory), args)
