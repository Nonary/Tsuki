"""Compare the real Windows AppContainer scene and linked QML using simulated PC services."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import traceback

from test_launcher_actions import EDITOR, HELPER, INTERRUPTED

TESTS = Path(__file__).resolve().parent
DEMO = TESTS.parents[2] / "examples/providers/controller-launcher"


def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def stage(case, ui, rcc):
    core = ui / "core-plugins"
    # This is a fresh copy of the test package. Never touch the input.
    if core.exists():
        shutil.rmtree(core)
    core.mkdir()
    if case in ("save", "hotplug"):
        name = "core.launcher-ui.controller-demo"
        qrc = DEMO / "scene.qrc"
        shutil.copyfile(DEMO / "launcher-ui.json", core / "launcher-ui.json")
    else:
        suffix = {"routes": "routes", "interrupt": "interrupted", "editor": "edit-test"}.get(case, "lifecycle")
        name = "core.launcher-ui." + suffix
        if case in ("interrupt", "editor"):
            (ui / "Main.qml").write_text(INTERRUPTED if case == "interrupt" else EDITOR)
        else:
            shutil.copyfile(TESTS / ("launcher_paths.qml" if case == "routes" else "launcher_lifecycle.qml"),
                            ui / "Main.qml")
        os.utime(ui / "Main.qml", (0, 0))
        qrc = ui / "routes.qrc"
        qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
        binding = dict(id=name, name="Launcher route example", contract="launcher-ui/1")
        if case == "editor":
            binding.update(name="Settings example", settings=[
                dict(key="compact", kind="boolean", label="Compact", default=False)])
        (core / "launcher-ui.json").write_text(json.dumps(binding))
    resource = core / (name + ".rcc")
    subprocess.run([rcc, "--binary", qrc, "-o", resource], check=True)
    if case in ("cancel", "mismatch", "lifecycle"):
        shutil.copyfile(TESTS / "launcher_lifecycle.py", ui / "companion.py")
    else:
        (ui / "companion.py").write_text(HELPER)
    return name, resource


def exercise(args, phase, ui, host):
    name, resource = stage(phase, ui, args.rcc)
    original = digest(resource)
    print(resource.name, original, flush=True)
    observed = []
    for mode in args.modes:
        if phase in ("editor", "interrupt") and mode != "worker":
            continue
        home = ui / (mode + "-" + phase)
        home.mkdir()
        env = {k: v for k, v in os.environ.items()
               if not k.startswith(("STREAMING_", "TSUKI_", "QT_", "QML_", "TEST_", "PRIVATE_", "GAMEPAD_UI", "REAL_TEST_"))}
        env.update(HOME=home.as_posix(), APPDATA=str(home), LOCALAPPDATA=str(home),
                   TEMP=str(home), TMP=str(home), TSUKI_BRIDGE_FIXTURE=home.as_posix(),
                   PATH=os.pathsep.join([str(Path(sys.executable).parent), env["PATH"]]),
                   QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", QT_FORCE_STDERR_LOGGING="1",
                   QT_QPA_FONTDIR=str(TESTS.parent / "assets"), QML_DISABLE_DISK_CACHE="1",
                   STREAMING_CORE_SANDBOX="on", TEST_SCENE=mode)
        restarts = {"save": ["save", "reopen"], "editor": ["editor", "editor-reopen"]}
        for case in restarts.get(phase, [phase]):
            for receipt in ("artwork", "calibrated", "launched", "tested", "listed", "requests"):
                (ui / receipt).unlink(missing_ok=True)
            print("RUN", mode, case, flush=True)
            result = subprocess.run([host], cwd=ui, env=dict(env, TEST_PHASE=case),
                                    capture_output=True, timeout=75)
            output = (result.stderr + result.stdout).decode(errors="replace")
            print(output, flush=True)
            marker = "isolated external " + name
            if (result.returncode or digest(resource) != original or
                    (mode == "worker") != (marker in output)):
                raise RuntimeError((mode, case, result.returncode, marker))
            if case in ("editor", "editor-reopen"):
                backend = ui.parent / "tsuki-ui-backend.exe"
                status = subprocess.check_output([backend, "plugins", "manage", "state"], cwd=ui.parent, env=env, timeout=15)
                pages = json.loads(status.splitlines()[-1])["state"]["settings"]["pages"]
                assert next(row["config"] for row in pages if row["id"] == name) == {"compact": True}
            if case == "hotplug":
                assert (ui / "requests").read_text().splitlines() == [
                    "ui-controllers-v1 A+,B+", "ui-controllers-v1 A+,C+", "ui-controllers-v1 empty",
                    "ui-controllers-v1 A+,C+", "ui-controllers-v1 A+,C+", "ui-controllers-set-v1 A+,C+"]
            if case in ("save", "reopen", "routes"):
                observed.append((ui / "launched").read_bytes())
            if case in ("save", "reopen"):
                assert (ui / "layout").read_text() == "B-,A+"
            print("PASS", mode, case, "simulated PC, offscreen QML", flush=True)
        (ui / "layout").unlink(missing_ok=True)
        if phase == "editor":
            print("PASS approved own-page save, editor handoff and restart, rejected stale, unknown and cross-page edits")
        if phase == "save":
            print("PASS approved controller order, visibility, network command, stream settings and game override across restarts")
        if phase == "hotplug":
            print("PASS", mode, "controller change, empty list, decline, two manual refreshes and one approved edit")
    if len(set(observed)) > 1:
        raise RuntimeError("Launch parameters differ")


if __name__ == "__main__":
    if sys.platform != "win32":
        raise SystemExit("Run on an interactive Windows desktop")
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("package", "host", "companion", "rcc"):
        parser.add_argument("--" + key, required=True, type=Path)
    parser.add_argument("--modes", choices=("worker", "linked"), nargs="+", default=["worker", "linked"])
    phases = ["routes", "cancel", "mismatch", "lifecycle", "save", "hotplug", "interrupt", "editor"]
    parser.add_argument("--cases", choices=phases, nargs="+", default=phases)
    options = parser.parse_args()
    if not __debug__:
        raise SystemExit("Run with assertions enabled")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "package"
        shutil.copytree(options.package, root, ignore=shutil.ignore_patterns("core-plugins"))
        (root / "portable.dat").touch()
        ui = root / "UI"
        host = ui / "test-launcher-actions.exe"
        shutil.copyfile(options.host, host)
        shutil.copyfile(options.companion, ui / "mock-companion.exe")
        for file in (ui / "Tsuki.exe", root / "tsuki-ui-backend.exe", host, ui / "mock-companion.exe"):
            if file.exists():
                print(file.name, digest(file), flush=True)
        failed = []
        for phase in options.cases:
            try:
                exercise(options, phase, ui, host)
            except Exception:
                traceback.print_exc()
                failed.append(phase)
                (ui / "layout").unlink(missing_ok=True)
        if failed:
            raise SystemExit("Failed phases: " + ", ".join(failed))
