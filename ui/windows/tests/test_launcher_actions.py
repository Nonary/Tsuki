#!/usr/bin/env python3
"""Compare the same RCC in a linked scene and in the real isolated worker."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile

# A standalone settings-only scene uses the portable plugin-settings/1
# adapter. Permission checks are repeated on the other side of this pipe.
EDITOR = r"""
import QtQuick
Window {
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    visible: true
    width: 1280
    height: 720
    readonly property var manager: backend.plugins
    readonly property var page: manager.settingsPages.find(p => p.contract === "launcher-ui/1")
    property string original: ""
    property int stage: 0
    Component.onCompleted: {
        if (!launcherPreferences.restrictedScene) Qt.exit(15);
        if (launcherPreferences.displayMode === "maximized") showMaximized();
    }
    function routePadButton(family, button) {
        if (!page?.revision || manager.busy) return 0;
        const own = manager.providers.find(provider => provider.id === page.id);
        if (!manager.loaded || own?.name !== "Settings example" || own.contract !== "launcher-ui/1" ||
            !own.packaged || Object.keys(own).some(key => !["id", "name", "contract", "packaged", "version"].includes(key))) {
            Qt.exit(18);
            return 0;
        }
        if (button === "north") {
            if (manager.message) Qt.exit(19);
            launcherPreferences.sandboxCorePlugins = false;
            launcherPreferences.pluginGuestAdmin = true;
            launcherPreferences.pluginGpu = "0000:01:00.0";
            launcherPreferences.drawGpu = "core.video-draw.demo=0000:01:00.0";
            if (!launcherPreferences.sandboxCorePlugins || !launcherPreferences.activeCoreSandbox ||
                launcherPreferences.pluginGuestAdmin || launcherPreferences.pluginGpu || launcherPreferences.drawGpu ||
                launcherPreferences.pluginGpus.length) Qt.exit(16);
            launcherPreferences.controllerFullscreen = false;
            launcherPreferences.displayMode = "maximized";
            launcherPreferences.testMode = true;
            backend.setReducedMotion(false);
            if (manager.settingsPages.some(p => p.id !== page.id && p.revision)) Qt.exit(10);
            manager.run("save-settings", ["core.launcher-ui.other", page.revision, "{}"]);
            if (manager.ok || manager.busy || manager.code !== "read_only" || !manager.message) Qt.exit(11);
            manager.run("save-settings", [page.id, "0".repeat(64), "{}"]);
            if (manager.ok || manager.busy || manager.code !== "read_only") Qt.exit(12);
            original = page.revision;
            stage = 1;
            manager.run("save-settings", [page.id, original, '{"unknown":true}']);
        } else if (button === "south" && stage >= 2 && !page.config.compact) {
            stage++;
            manager.run("save-settings", [page.id, original, '{"compact":true}']);
        } else if (button === "west" && page.config.compact && page.overridden.includes("compact")) {
            if (launcherPreferences.controllerFullscreen || launcherPreferences.displayMode !== "maximized" ||
                backend.reducedMotion() || launcherPreferences.testMode !== !!original) Qt.exit(17);
            if (original) {
                if (original === page.revision || stage !== 5) Qt.exit(13);
                manager.run("save-settings", [page.id, original, "{}"]);
                if (manager.ok || manager.busy || manager.code !== "read_only") Qt.exit(14);
            }
            manager.showSettings(page.id);
        }
        return 0;
    }
    Connections {
        target: manager
        function onChanged() {
            if (manager.busy || manager.action !== "save-settings") return;
            if (stage === 1 && !manager.ok && manager.code === "declined" && manager.message) {
                stage = 2;
                manager.showSettings();
            } else if (stage === 3 && manager.ok && !manager.message && page?.config.compact) {
                stage = 5;
            }
        }
    }
}
"""

# A failing scene first asks for an out-of-scope profile. Only a rejection
# advances to the in-scope prompt, which must disappear as the worker exits.
INTERRUPTED = r"""
import QtQuick
Window {
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    visible: true
    width: 1280
    height: 720
    property bool awaiting: false
    function routePadButton(family, button) {
        if (button === "south" && !awaiting)
            backend.actions.saveStream("192.0.2.253", "", {video: {kbps: 34500}});
        return 0;
    }
    Connections {
        target: backend.actions
        function onFinished(action, ok, value) {
            if (action !== "saveStream" || awaiting || ok) return;
            awaiting = backend.actions.forgetPc("192.0.2.4");
            if (awaiting) crash.start();
        }
    }
    Timer { id: crash; interval: 450; onTriggered: Qt.exit(17) }
}
"""

HELPER = r"""#!/usr/bin/python3
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
root = Path(__file__).resolve().parent
cmd = sys.argv[1]
routes = os.environ.get("TEST_PHASE") == "routes"
hotplug = os.environ.get("TEST_PHASE") == "hotplug"
assert cmd in {"ui-status-v1", "ui-library-v3", "stream", "test-network", "ui-controllers-v1",
               "ui-controllers-set-v1", "ui-calibration-v1", "ui-operation-v1", "ui-cover-v2"}
if cmd == "ui-status-v1":
    assert sys.argv[2:] == ["192.0.2.4"]
    print("unavailable 61" if (root / "offline").exists() else "paired 61")
elif cmd == "ui-library-v3":
    assert sys.argv[2:] == ["192.0.2.4"]
    print("host 61 5043 1")
    print("meta 0 48084 1 0    " + b"02:12:34:56:78:9a".hex() + " 1")
    if routes:
        print("multiseat local 0 42 0123456789abcdef0123456789abcdef")
        print("fields", json.dumps({"fields":{"Hint":["one","two"]},"overflow":["LongList"]}).encode().hex())
    print("42 0 41")
elif cmd == "ui-calibration-v1":
    assert routes and sys.argv[3:6] == ["192.0.2.4", "61", "60"]
    proof = "0123456789abcdef"*4
    with (root / "calibrated").open("a", newline="\n") as output:
        print(sys.argv[2], file=output)
    if sys.argv[2] == "bandwidth":
        assert sys.argv[6:] == ["1"]
        print("budget", proof, "100000 100000 120000 125 21910 21910")
    elif sys.argv[2] == "decoder":
        assert sys.argv[6:] == ["1", proof, "100000"]
        print("testing 3")
        for i in range(16):
            print("cell", i, "measured 95000 80000 3 1 19.000" if i == 3 else "unavailable hdr")
    else:
        assert sys.argv[2] == "verify" and sys.argv[6:] == [proof, "pyrowave"]
        print("verified", proof)
elif cmd == "ui-operation-v1":
    assert routes and sys.argv[2:] == ["192.0.2.4", "61"] and json.load(sys.stdin) == {"operation": "sample"}
    print(json.dumps({"status":409, "body":"616263", "private":"hidden"}))
elif cmd == "ui-cover-v2":
    assert routes and sys.argv[2:] == ["192.0.2.4", "42", "61"]
    (root / "artwork").touch()
    # Simulate a download completing after the first selection gesture.
    import time
    time.sleep(0.4)
    sys.stdout.buffer.write((root / "cover.png").read_bytes())
elif cmd == "stream":
    (root / "launched").write_bytes("\n".join(sys.argv[1:]).encode())
    if routes:
        print("ui-fields", json.dumps({"fields":{"Hint":["one"]}}).encode().hex())
        print("ui-stage Starting")
        print("ui-warning notice")
    print("live media connection started")
elif cmd == "test-network":
    assert sys.argv[2:] == ["192.0.2.4"]
    expected = "Test infrastructure unreachable; the result is inconclusive."
    if os.environ.get("PRIVATE_CONNECTIVITY_TEST"):
        if [name for _, name in socket.if_nameindex()] != ["lo"]:
            sys.exit(1)
        result = subprocess.run([os.environ["PRIVATE_CONNECTIVITY_TEST"], *sys.argv[1:]],
                                stdout=subprocess.PIPE, text=True, check=True, timeout=25)
        assert result.stdout.strip() == expected
        print(result.stdout.strip())
    else:
        print(expected)
    (root / "tested").write_text(sys.argv[2])
else:
    assert len(sys.argv) == 2
    (root / "listed").touch()
    file = root / "layout"
    layout = file.read_text() if file.exists() else "A+,B+"
    def rows():
        if hotplug and not layout:
            return []
        return [{"id": key.lower() * 32, "family": "xbox", "visible": value == "+",
                 "telemetry": False, "telemetryAvailable": False} for key, value in layout.split(",")]
    if hotplug:
        with (root / "requests").open("a", newline="\n") as audit:
            print(cmd, layout or "empty", file=audit)
    if cmd == "ui-controllers-set-v1":
        edits = json.load(sys.stdin)["controllers"]
        assert sorted(e["id"] for e in edits) == sorted(p["id"] for p in rows())
        assert all(set(e) == {"id","visible","telemetry"} and e["telemetry"] is False for e in edits)
        layout = ",".join(e["id"][0].upper() + ("+" if e["visible"] else "-") for e in edits)
        file.write_text(layout)
    print(json.dumps({"controllers": rows()}))
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--gamepad-ui", type=Path,
                        help="Also exercise the migrated Gamepad UI. Supply only a trusted core-plugins directory, as this also tests linked mode.")
    net = parser.add_mutually_exclusive_group()
    net.add_argument("--private-wake", action="store_true", help="Capture a Wake-on-LAN packet in a fresh Linux network namespace")
    net.add_argument("--private-connectivity", type=Path, help="Use a real Tsuki binary for the network test in an offline network namespace")
    net.add_argument("--stream-backend", type=Path, help="Use a real Tsuki companion and independent headless SDK providers for stream handoff")
    net.add_argument("--routes", action="store_true", help="Compare additional public operations with a simulated PC and measurements")
    net.add_argument("--lifecycle", action="store_true", help="Exercise discovery, pairing, cancellation, library restore and viewer lifecycle in a private network")
    net.add_argument("--window-mode", action="store_true", help="Check controller fullscreen in the stock launcher")
    net.add_argument("--hotplug", action="store_true", help="Compare trusted controller changes and prompt-free refresh in both launch modes")
    args = parser.parse_args()
    wake = args.private_wake or args.lifecycle
    if (wake or args.private_connectivity) and os.environ.get("PRIVATE_LAUNCHER_NETWORK") != "1":
        # No physical interfaces are visible. Give loopback a TEST-NET route
        # so the application can send the exact limited-broadcast packet.
        setup = ("ip link set lo up; ip addr add 192.0.2.1/24 dev lo; "
                 "ip route add 255.255.255.255/32 dev lo; ") if wake else ""
        user = "--map-root-user" if wake else "--map-current-user"
        subprocess.run(["unshare", "--user", user, "--net", "--", "sh", "-ec",
                        setup + 'export PRIVATE_LAUNCHER_NETWORK=1; exec "$@"',
                        "private-launcher", sys.executable, str(Path(__file__).resolve()), *sys.argv[1:]], check=True)
        return
    if wake or args.private_connectivity:
        if [name for _, name in socket.if_nameindex()] != ["lo"]:
            raise RuntimeError("The network test requires a loopback-only namespace")
    if args.private_connectivity:
        print("Using real offline connectivity test", args.private_connectivity.resolve(), flush=True)
    scene = Path(__file__).resolve().parents[3] / "examples/providers/controller-launcher"
    rcc = Path(subprocess.check_output(["qmake6", "-query", "QT_HOST_LIBEXECS"], text=True).strip()) / "rcc"
    if args.window_mode:
        exercise_window_mode(args, rcc)
        return
    if args.routes or args.lifecycle:
        exercise_routes(args, rcc)
        return
    if args.stream_backend:
        exercise_editor(args, rcc)
        with tempfile.TemporaryDirectory() as temp:
            provider = Path(temp) / "core.host-provider.launcher-test.so"
            sdk = Path(__file__).resolve().parents[3] / "sdk/client/include"
            subprocess.run(["cc", "-std=c11", "-shared", "-fPIC", "-Wl,-z,defs", "-Wall", "-Wextra", "-Werror",
                            "-I", sdk, Path(__file__).with_name("launcher_provider.c"), "-o", provider], check=True)
            print(provider.name, hashlib.sha256(provider.read_bytes()).hexdigest(), flush=True)
            exercise(args, scene, rcc, provider=provider)
            if args.gamepad_ui:
                exercise(args, scene, rcc, gamepad=True, provider=provider)
        return
    exercise(args, scene, rcc)
    if args.gamepad_ui:
        exercise(args, scene, rcc, gamepad=True)


def exercise_window_mode(args, rcc):
    ui = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        core = root / "core-plugins"
        core.mkdir()
        launcher = root / "launcher"
        shutil.copy2(args.executable, launcher)
        shutil.copy2(ui / "core-ui/launcher-ui.json", core)
        subprocess.run([rcc, "--binary", ui / "ui.qrc", "-o", core / "core.launcher-ui.rcc"], check=True)
        # No layout helper. Exercise the bundled fallback with the same scene
        # and fresh preferences in each process.
        for mode in ("worker", "linked"):
            for phase in ("controller-fullscreen", "controller-windowed"):
                home = root / mode
                home.mkdir(exist_ok=True)
                env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / phase),
                           XDG_DATA_HOME=str(home / "data"), XDG_CACHE_HOME=str(home / "cache"),
                           QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                           QT_QUICK_CONTROLS_STYLE="Basic", TEST_SCENE=mode, TEST_PHASE=phase)
                subprocess.run([launcher], env=env, cwd=root, timeout=25, check=True)
                print("PASS", mode, phase, flush=True)


def exercise_routes(args, rcc):
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        core = root / "core-plugins"
        core.mkdir()
        launcher = root / "launcher"
        shutil.copy2(args.executable, launcher)
        helper = root / "tsuki"
        if args.lifecycle:
            shutil.copyfile(Path(__file__).with_name("launcher_lifecycle.py"), helper)
        else:
            helper.write_text(HELPER)
        helper.chmod(0o700)
        scene = "launcher_lifecycle.qml" if args.lifecycle else "launcher_paths.qml"
        shutil.copy(Path(__file__).with_name(scene), root / "Main.qml")
        # RCC embeds the copied file's timestamp, including milliseconds.
        os.utime(root / "Main.qml", (0, 0))
        qrc = root / "routes.qrc"
        qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
        name = "core.launcher-ui.lifecycle" if args.lifecycle else "core.launcher-ui.routes"
        resource = core / (name + ".rcc")
        subprocess.run([rcc, "--binary", qrc, "-o", resource], check=True)
        (core / "launcher-ui.json").write_text(json.dumps({
            "id": name, "name": "Launcher route example", "contract": "launcher-ui/1"}))
        print(resource.name, hashlib.sha256(resource.read_bytes()).hexdigest(), flush=True)
        for mode in ("worker", "linked"):
            if args.lifecycle:
                for phase in ("cancel", "mismatch", "lifecycle"):
                    home = root / (mode + "-" + phase)
                    home.mkdir()
                    env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
                               XDG_DATA_HOME=str(home / "data"), XDG_CACHE_HOME=str(home / "cache"),
                               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                               TEST_SCENE=mode, TEST_PHASE=phase, PRIVATE_WAKE_TEST="1", REAL_TEST_PROVIDER="0")
                    print(mode, phase, flush=True)
                    subprocess.run([launcher], env=env, cwd=root, timeout=40, check=True)
                    print("PASS", mode, phase, "with a simulated PC on a private network", flush=True)
                continue
            home = root / mode
            home.mkdir()
            env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
                       XDG_DATA_HOME=str(home / "data"), XDG_CACHE_HOME=str(home / "cache"),
                       QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                       TEST_SCENE=mode, TEST_PHASE="routes")
            subprocess.run([launcher], env=env, cwd=root, timeout=45, check=True)
            for receipt in ("artwork", "calibrated", "launched"):
                (root / receipt).unlink()
            print("PASS", mode, "launcher routes with a simulated PC and measurements", flush=True)


def exercise_editor(args, rcc):
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        core = root / "core-plugins"
        core.mkdir()
        (root / "portable.dat").touch()
        launcher = root / "launcher"
        backend = root / "tsuki"
        shutil.copy2(args.executable, launcher)
        shutil.copy2(args.stream_backend, backend)
        (root / "Main.qml").write_text(EDITOR)
        qrc = root / "editor.qrc"
        qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
        name = "core.launcher-ui.edit-test"
        subprocess.run([rcc, "--binary", qrc, "-o", core / (name + ".rcc")], check=True)
        (core / "launcher-ui.json").write_text(json.dumps({
            "id": name, "name": "Settings example", "contract": "launcher-ui/1",
            "settings": [{"key": "compact", "kind": "boolean", "label": "Compact", "default": False}]}))
        env = dict(os.environ, HOME=temp, XDG_CONFIG_HOME=str(root / "config"),
                   XDG_DATA_HOME=str(root / "data"), XDG_CACHE_HOME=str(root / "cache"),
                   QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   TEST_SCENE="worker", STREAMING_CORE_SANDBOX="on")
        for phase in ("editor", "editor-reopen"):
            subprocess.run([launcher], env=dict(env, TEST_PHASE=phase), cwd=root, timeout=25, check=True)
            status = subprocess.check_output([backend, "plugins", "manage", "state"], cwd=root, env=env)
            pages = json.loads(status.splitlines()[-1])["state"]["settings"]["pages"]
            assert next(row["config"] for row in pages if row["id"] == name) == {"compact": True}
        print("PASS approved own-page save, editor handoff and restart, rejected stale, unknown and cross-page edits")
        print("Verified loaded provider snapshot, public fields, read-only and decline messages and clearing on save")


def exercise(args, scene, rcc, gamepad=False, provider=None):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        core = root / "core-plugins"
        core.mkdir()
        if gamepad:
            resource, = args.gamepad_ui.glob("core.launcher-ui.*.rcc")
            shutil.copy(resource, core)
            shutil.copy(args.gamepad_ui / "launcher-ui.json", core)
        else:
            resource = core / "core.launcher-ui.controller-demo.rcc"
            subprocess.run([rcc, "--binary", scene / "scene.qrc", "-o", resource], check=True)
            shutil.copy(scene / "launcher-ui.json", core)
        exe = root / "launcher"
        shutil.copy(args.executable, exe)
        helper = root / "tsuki"
        if provider:
            (root / "portable.dat").touch()
            shutil.copy2(args.stream_backend, helper)
            shutil.copy2(provider, core)
            for slot in ("host-provider", "session-provider"):
                row = {"id": "core." + slot + ".launcher-test", "contract": slot + "/1", "name": slot}
                if slot == "session-provider":
                    row["library"] = provider.stem
                (core / (slot + ".json")).write_text(json.dumps(row))
        else:
            helper.write_text(HELPER)
            helper.chmod(0o700)
        print(resource.name, hashlib.sha256(resource.read_bytes()).hexdigest(), flush=True)
        results = []
        for mode in ("worker", "linked"):
            home = root / mode
            home.mkdir()
            env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
                       XDG_CACHE_HOME=str(home / "cache"), XDG_DATA_HOME=str(home / "data"),
                       QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", TEST_SCENE=mode,
                       GAMEPAD_UI="1" if gamepad else "0",
                       PRIVATE_CONNECTIVITY_TEST=str(args.private_connectivity.resolve()) if args.private_connectivity else "",
                       PRIVATE_WAKE_TEST="1" if args.private_wake else "0")
            if provider:
                env.update(STREAMING_CORE_SANDBOX="on" if mode == "worker" else "off", SDL_AUDIODRIVER="dummy",
                           SDL_VIDEODRIVER="dummy", REAL_TEST_PROVIDER="1")
                # A PC profile without its game override must fail before
                # opening the session role. Only the intended modes can pass.
                negative = subprocess.run([helper, "stream", "demo:7", "42", "--launch",
                                           "--mode=1920x1080x60", "--bitrate=20000", "--library-host=61"],
                                          cwd=root, env=env, capture_output=True, text=True, timeout=15)
                assert negative.returncode and "failed authorize" in negative.stderr, negative
                assert "opened core.session-provider" not in negative.stderr
                print(mode, "incorrect PC-only request rejected before opening the session", flush=True)
                for phase in ("save", "reopen"):
                    print(mode, phase, flush=True)
                    subprocess.run([exe], cwd=root, env=dict(env, TEST_PHASE=phase), timeout=35, check=True)
                    assert (core / provider.name).read_bytes() == provider.read_bytes()
                continue
            env.pop("REAL_TEST_PROVIDER", None)
            if args.hotplug:
                subprocess.run([exe], cwd=root, env=dict(env, TEST_PHASE="hotplug"), timeout=35, check=True)
                requests = root / "requests"
                assert requests.read_text().splitlines() == [
                    "ui-controllers-v1 A+,B+", "ui-controllers-v1 A+,C+", "ui-controllers-v1 empty",
                    "ui-controllers-v1 A+,C+", "ui-controllers-v1 A+,C+", "ui-controllers-v1 A+,C+", "ui-controllers-set-v1 A+,C+"]
                requests.unlink()
                (root / "layout").unlink()
                print("PASS", mode, "controller change, empty list, two manual refreshes and one edit", flush=True)
                continue
            if mode == "worker" and not gamepad:
                # Use a distinct launcher binding for this activation, then
                # restart in the same disposable application profile.
                failed = "core.launcher-ui.interrupted"
                (root / "Main.qml").write_text(INTERRUPTED)
                qrc = root / "fixture.qrc"
                qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>')
                subprocess.run([rcc, "--binary", qrc, "-o", core / (failed + ".rcc")], check=True)
                binding = core / "launcher-ui.json"
                original = binding.read_text()
                binding.write_text(original.replace("core.launcher-ui.controller-demo", failed))
                subprocess.run([exe], cwd=root, env=dict(env, TEST_PHASE="interrupt"), timeout=25, check=True)
                binding.write_text(original)
            for phase in ("save", "reopen"):
                if gamepad and phase == "reopen":
                    (root / "offline").touch()
                for name in ("launched", "tested", "listed"):
                    (root / name).unlink(missing_ok=True)
                print(mode, phase, flush=True)
                subprocess.run([exe], cwd=root, env=dict(env, TEST_PHASE=phase), timeout=45, check=True)
                results.append((root / "launched").read_bytes())
                assert (root / "layout").read_text() == "B-,A+"
            (root / "layout").unlink()
        if args.hotplug:
            return
        if provider:
            print("PASS same launcher and independent native provider binaries across modes and process restarts")
            return
        assert len(set(results)) == 1, "Launch arguments changed across modes or restarts"
        print("PASS prompt-free controller order and visibility, approved network command, persistent stream settings and game override")


if __name__ == "__main__":
    main()
