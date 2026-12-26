#!/usr/bin/env python3
"""Two real Tsuki stream processes. Disposable paired peers stop before RTSP."""
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from contextlib import ExitStack
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit, parse_qs

protocol = runpy.run_path(str(Path(__file__).with_name("test-client-protocol.py")))
FEATURE = ('<VibeshinePlugins version="1"><Feature provider="multiuser" id="multiseat" '
           'client="core.multiseat" version="1" capability="{}"/></VibeshinePlugins>')


class Peer(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        host = self.server
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        status = 200
        if url.path == "/serverinfo":
            state = "BUSY" if host.game else "FREE"
            body = (f"<hostname>Test</hostname><uniqueid>{host.role}</uniqueid>"
                    f"<state>TEST_SERVER_{state}</state><currentgame>{host.game}</currentgame>"
                    "<appversion>7.1.431.-1</appversion><PairStatus>1</PairStatus>"
                    "<ServerCodecModeSupport>1</ServerCodecModeSupport>" + protocol["PAIRED"] + host.flags)
        elif url.path == "/applist":
            body = f"<App><ID>42</ID><AppTitle>{host.title}</AppTitle></App>"
        else:
            # Keep only the operation and non-sensitive app preconditions.
            host.requests.append((url.path, query.get("appid"), query.get("pairedSessionApp")))
            host.arrived.set()
            host.release.wait(10)
            status, body = 409, "<gamesession>0</gamesession>"
        data = f'<root status_code="{status}">{body}</root>'.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def run(root, backend, stack, ports=None):
    exe = root / "moonlight-7"
    shutil.copy2(backend, exe)
    (root / "portable.dat").touch()
    env = dict(os.environ, HOME=str(root), XDG_CONFIG_HOME=str(root / "config"),
               XDG_DATA_HOME=str(root / "data"), TSUKI_LIBRARY_FEATURES="1",
               XDG_RUNTIME_DIR=str(root), WAYLAND_DISPLAY="seat-test",
               SDL_VIDEODRIVER="wayland", SDL_AUDIODRIVER="dummy")
    # Keep both native windows off the operator's desktop.
    compositor_env = {k: v for k, v in env.items() if k not in
                      ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "XAUTHORITY")}
    compositor = subprocess.Popen(["dbus-run-session", "--", "kwin_wayland", "--virtual",
                                   "--no-lockscreen", "--no-global-shortcuts", "--socket", "seat-test"],
                                  env=compositor_env, start_new_session=True,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def stop():
        if compositor.poll() is None:
            os.killpg(compositor.pid, 15)
            compositor.wait(timeout=5)
    stack.callback(stop)
    for _ in range(100):
        if (root / "seat-test").exists():
            break
        time.sleep(.05)
    else:
        raise RuntimeError("private KWin compositor unavailable")

    def seat(role):
        peer = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Peer))
        peer.role, peer.flags, peer.title = role, FEATURE.format(role), "Orbit"
        peer.game, peer.requests = 0, []
        peer.arrived, peer.release = threading.Event(), threading.Event()
        source = root / role
        source.mkdir()
        protocol["pair"](source, peer)
        profile, = (source / "config/moonlight-7").glob("*.pair")
        dest = root / "config/moonlight-7" / profile.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        profile.write_text(profile.read_text().replace(protocol["HOST"], role))
        profile.rename(dest)
        threading.Thread(target=peer.serve_forever, daemon=True).start()
        stack.callback(peer.shutdown)
        stack.callback(peer.release.set)
        return peer

    if ports:
        base, port = ports
    else:
        console, isolated = seat("console"), seat("isolated")
        base, port = console.server_port, isolated.server_port
    address = f"127.0.0.1:{base}"
    local = port == base
    isolated_flag = "--seat=isolated" if local else f"--seat=isolated:{port}"
    app = "1" if ports else "42"

    def command(*args):
        return subprocess.check_output([exe, *args], env=env, text=True, timeout=12)

    def settings(enabled):
        state = json.loads(command("plugins", "manage", "state"))["state"]
        page, = [p for p in state["settings"]["pages"] if p["id"] == "core.multiseat"]
        assert page["contract"] == "multiseat/1"
        assert json.loads(command("plugins", "manage", "save-settings", page["id"],
                                  page["revision"], json.dumps(dict(enabled=enabled, port=port))).splitlines()[-1])["ok"]

    def stream(*args):
        return subprocess.Popen([exe, "stream", address, app, library, "--managed-plugins", *args],
                                env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def failed(proc):
        out, err = proc.communicate(timeout=14)
        assert proc.returncode > 0, (out, err)
        return err

    def snapshot():
        return command("ui-library-v3", address)

    def refuse(*args):
        before = [len(h.requests) for h in (console, isolated)]
        failed(stream(*args))
        assert before == [len(h.requests) for h in (console, isolated)]

    initial = snapshot()
    library = "--library-host=" + initial.splitlines()[0].split()[1]
    assert "multiseat disabled 0" in initial
    if not ports:
        refuse(isolated_flag)
    settings(True)
    assert ("multiseat local 0" if local else f"multiseat ready {port}") in snapshot()
    if ports:
        # Both Amaterasu fixtures intentionally lack a capture device. Each
        # accepted HTTPS launch saves its own resume record before RTSP.
        left = stream(isolated_flag)
        right = stream("--seat=console", "--launch")
        for proc in (left, right):
            out, err = proc.communicate(timeout=40)
            assert proc.returncode > 0 and "requesting video profile" in out, (out, err)
        if local:
            assert len(list((root / "config/moonlight-7").glob("*.pair"))) == 1
        for index, endpoint in enumerate(ports):
            folder = root / "config/moonlight-7"
            expected = (folder / f"127.0.0.1_{endpoint}.pair").read_text().splitlines()[1]
            suffix = ".parallel" if local and index else ""
            path = folder / f"127.0.0.1_{endpoint}{suffix}.resume.json"
            assert path.exists(), f"No accepted launch for fixture port {endpoint}"
            record = json.loads(path.read_text())
            assert record["app"] == 1 and record["host"] == expected
        print("Amaterasu accepted independent Tsuki launches for Desktop")
        return
    for malformed in ["", FEATURE.format("console") * 2,
                      FEATURE.format("console").replace("core.multiseat", "http://invalid"),
                      FEATURE.format("console").replace('version="1"', 'version="2"')]:
        console.flags = malformed
        assert "multiseat ready" not in snapshot()
        refuse(isolated_flag)
    console.flags = FEATURE.format("console")
    isolated.flags = FEATURE.format("console")
    assert f"multiseat incompatible {port}" in snapshot()
    refuse(isolated_flag)
    isolated.flags = FEATURE.format("isolated")
    profile = root / "config/moonlight-7" / f"127.0.0.1_{port}.pair"
    absent = profile.with_suffix(".absent")
    profile.rename(absent)
    assert f"multiseat unpaired {port}" in snapshot()
    refuse(isolated_flag)
    absent.rename(profile)
    isolated.title = "Another game"
    refuse(isolated_flag)
    isolated.title = "Orbit"
    first = stream(isolated_flag)
    if not isolated.arrived.wait(6):
        raise AssertionError(failed(first))
    second = stream("--seat=console", "--launch")
    if not console.arrived.wait(6):
        raise AssertionError(failed(second))
    assert first.poll() is None and second.poll() is None
    assert isolated.requests == [("/seat-v1/isolated/launch", ["42"], None)]
    assert console.requests == [("/seat-v1/console/launch", ["42"], None)]
    console.release.set()
    assert "No stream was replaced" in failed(second)
    assert first.poll() is None
    isolated.release.set()
    assert "No stream was replaced" in failed(first)
    isolated.game = 42
    failed(stream(isolated_flag))
    assert isolated.requests[-1] == ("/seat-v1/isolated/resume", ["42"], ["42"])
    assert len(console.requests) == 1
    isolated.game = 43
    refuse(isolated_flag)
    settings(False)
    refuse(isolated_flag)
    console.flags = ""
    failed(stream("--launch"))
    assert console.requests == [("/seat-v1/console/launch", ["42"], None), ("/launch", ["42"], None)]
    assert len(isolated.requests) == 2
    print("Paired Multiseat discovery, concurrent launch, resume, refusal and legacy launch passed")


if __name__ == "__main__":
    if len(sys.argv) == 6 and sys.argv[2] == "--fixture":
        with ExitStack() as cleanup:
            run(Path(sys.argv[3]), Path(sys.argv[1]), cleanup, tuple(map(int, sys.argv[4:])))
    else:
        with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
            run(Path(tmp), Path(sys.argv[1]), cleanup)
