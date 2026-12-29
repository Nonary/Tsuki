"""Check the same trusted test DLL in AppContainer and linked Qt, then a signed RCC update."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile

UI = Path(__file__).resolve().parents[1]
SDK = UI.parents[1] / "sdk"


def exercise(args, root):
    package = root / "package"
    shutil.copytree(args.package, package, ignore=shutil.ignore_patterns("core-plugins"))
    (package / "portable.dat").touch()
    ui = package / "UI"
    launcher = ui / "Tsuki.exe"
    backend = package / "tsuki-ui-backend.exe"
    core = ui / "core-plugins"
    core.mkdir()
    env = {k: v for k, v in os.environ.items() if not k.startswith(("STREAMING_", "TSUKI_", "QT_", "QML_"))}
    env.update(HOME=str(root), LOCALAPPDATA=str(root), APPDATA=str(root), TEMP=str(root), TMP=str(root),
               STREAMING_CORE_SANDBOX="on", QT_FORCE_STDERR_LOGGING="1", QT_QPA_PLATFORM="offscreen",
               QT_QUICK_BACKEND="software", QT_QPA_FONTDIR=str(UI / "assets"), QML_DISABLE_DISK_CACHE="1")
    system = Path(os.environ["SystemRoot"])
    env["PATH"] = os.pathsep.join(map(str, [system / "System32", system]))

    def command(*argv, success=True):
        result = subprocess.run(argv, cwd=argv[0].parent, env=env, timeout=90, capture_output=True)
        print(result.stderr.decode(errors="replace"), flush=True)
        if success != (result.returncode == 0):
            raise RuntimeError((argv[1:], result.returncode))
        return result

    def trace(*files):
        for file in files:
            print(file.name, hashlib.sha256(file.read_bytes()).hexdigest(), flush=True)

    owner = "core.launcher-ui.fixture.policy"
    binding = dict(id=owner, name="Independent review", contract="launcher-ui/1", version="1.0.0",
                   privileges=dict(level="user", required=[], optional=[]))
    (core / "launcher-ui.json").write_text(json.dumps(binding))
    module = ui / "qml/Fixture/Policy"
    module.mkdir(parents=True)
    (module / "qmldir").write_text("module Fixture.Policy\nplugin fixture-policy\n")
    image = module / "fixture-policy.dll"
    shutil.copyfile(args.helper, image)
    scene = runpy.run_path(str(SDK / "client/qt/tests/test-scene-helper.py"))["SCENE"]
    (root / "Main.qml").write_text(scene)
    qrc = root / "scene.qrc"
    qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
    resource = core / (owner + ".rcc")
    subprocess.run([args.rcc, "--binary", qrc, "-o", resource], check=True)
    trace(launcher, backend, image, resource)
    isolated = command(launcher, "--smoke-test").stderr
    assert b"PASS independent worker" in isolated and b"RGB32" in isolated
    assert b"isolated external " + owner.encode() in isolated and b"PASS independent linked" not in isolated
    linked = command(launcher, "--smoke-test-native").stderr
    assert b"PASS independent linked" in linked and b"PASS independent worker" not in linked
    image.rename(module / "unselected.dll")
    negative = command(launcher, "--smoke-test", success=False)
    assert negative.returncode == 1 and b"PASS independent" not in negative.stderr
    print("PASS independent helper in both modes and missing helper refused without fallback", flush=True)

    # Only test package copies are changed. No installed app or publisher key is used.
    resource.unlink()
    shutil.copyfile(UI / "core-ui/launcher-ui.json", core / "launcher-ui.json")
    artifact = core / "core.launcher-ui.rcc"
    subprocess.run([args.rcc, "--binary", "--no-compress", UI / "ui.qrc", "-o", artifact], check=True)
    trace(artifact)
    key = root / "test.key"
    subprocess.run(["openssl", "genpkey", "-algorithm", "Ed25519", "-out", key], check=True)
    public = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "der"])
    config = root / "pins.json"
    name = "client.launcher.ui"
    config.write_text(json.dumps({name: dict(key=public[-32:].hex(), native=True, repository=str(root / name))}))
    env["STREAMING_MODULES"] = str(config)
    publish = runpy.run_path(str(SDK / "modules/publish.py"))["publish"]
    publish(root / name, key, artifact, name, "launcher-ui/1", "x86_64-pc-windows-gnu", "4.0.0")
    command(backend, "modules", "update", name)
    signed = command(launcher, "--smoke-test").stderr
    assert b"isolated external core.launcher-ui " in signed and b"RGB32" in signed
    assert b"isolated external" not in command(launcher, "--smoke-test-bundled").stderr
    # The native control has to load the signed module. A damaged local
    # sidecar prevents an accidental success from the bundled RCC.
    artifact.write_bytes(b"invalid test copy")
    assert b"loaded core.launcher-ui " in command(launcher, "--smoke-test-native").stderr
    command(backend, "modules", "rollback", name)
    assert b"isolated external" not in command(launcher, "--smoke-test").stderr
    print("Signed Qt scene rendered offscreen in isolation and rolled back", flush=True)
    assert command(launcher, "--smoke-test-native", success=False).returncode == 1
    print("PASS client.launcher.ui launcher-ui/1 signed scene worked despite broken bundled RCC, "
          "rollback to broken scene refused", flush=True)


if __name__ == "__main__":
    if sys.platform != "win32" or not __debug__:
        raise SystemExit("Use Windows with Python assertions enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ("package", "helper", "rcc"):
        parser.add_argument("--" + field, type=Path, required=True)
    with tempfile.TemporaryDirectory() as path:
        exercise(parser.parse_args(), Path(path))
