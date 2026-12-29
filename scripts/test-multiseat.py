#!/usr/bin/env python3
"""Disposable paired peers. Add --headless for Linux/Windows policy and quit tests."""
import json
import os
from pathlib import Path
import re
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

SDK = Path(__file__).resolve().parents[1] / "sdk"
protocol = runpy.run_path(str(SDK / "runtime/tests/test-client-protocol.py"))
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
        if url.path in ("/serverinfo", "/seat-v1/isolated/serverinfo"):
            state = "BUSY" if host.game else "FREE"
            body = (f"<hostname>Test</hostname><uniqueid>{host.role}</uniqueid>"
                    f"<state>TEST_SERVER_{state}</state><currentgame>{host.game}</currentgame>"
                    "<appversion>7.1.431.-1</appversion><PairStatus>1</PairStatus>"
                    "<ServerCodecModeSupport>1</ServerCodecModeSupport>" + protocol["PAIRED"] + host.flags)
            if url.path == "/seat-v1/isolated/serverinfo" and host.game:
                body += f"<WorkerGeneration>{host.generation}</WorkerGeneration>"
        elif url.path == "/applist":
            body = f"<App><ID>42</ID><AppTitle>{host.title}</AppTitle></App>"
        elif url.path == "/seat-v1/isolated/cancel":
            host.requests.append((url.path, None, query.get("pairedSessionApp")))
            assert query["workerGeneration"] == [host.generation]
            assert query["pairedSessionApp"] == [str(host.game)]
            body = "<cancel>1</cancel>"
        else:
            # Keep only the operation and non-sensitive app preconditions.
            host.requests.append((url.path, query.get("appid"), query.get("pairedSessionApp")))
            if host.retire and url.path == "/seat-v1/isolated/resume":
                host.game = 0
            host.arrived.set()
            host.release.wait(10)
            status, body = 409, "<gamesession>0</gamesession>"
        data = f'<root status_code="{status}">{body}</root>'.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def start_display(root, env, stack):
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


def protect_profile(profile):
    """Use the client's normal DPAPI format for this newly minted test profile."""
    import ctypes as c
    from ctypes import wintypes as w

    class Blob(c.Structure):
        _fields_ = [("size", w.DWORD), ("data", c.c_void_p)]

    protect = c.WinDLL("crypt32", use_last_error=True).CryptProtectData
    protect.argtypes = [c.POINTER(Blob), w.LPCWSTR, c.POINTER(Blob), c.c_void_p,
                        c.c_void_p, w.DWORD, c.POINTER(Blob)]
    protect.restype = w.BOOL
    release = c.WinDLL("kernel32").LocalFree
    release.argtypes = [c.c_void_p]
    release.restype = c.c_void_p
    data = c.create_string_buffer(profile.read_bytes())
    source, result = Blob(len(data) - 1, c.addressof(data)), Blob()
    if not protect(source, None, None, None, None, 1, result):  # CRYPTPROTECT_UI_FORBIDDEN
        raise c.WinError(c.get_last_error())
    try:
        profile.write_bytes(c.string_at(result.data, result.size))
    finally:
        release(result.data)


def run(root, backend, stack, ports=None, hosted=False, *, sandbox_mode=None):
    exe = root / ("tsuki.exe" if os.name == "nt" else "tsuki")
    shutil.copy2(backend, exe)
    (root / "portable.dat").touch()
    env = dict(os.environ, HOME=str(root), XDG_CONFIG_HOME=str(root / "config"),
               XDG_DATA_HOME=str(root / "data"), STREAMING_LIBRARY_FEATURES="1",
               XDG_RUNTIME_DIR=str(root), WAYLAND_DISPLAY="seat-test",
               SDL_VIDEODRIVER="wayland", SDL_AUDIODRIVER="dummy")
    if sandbox_mode is None:
        start_display(root, env, stack)
    else:
        # Real streams require a native display. Exercise paired policy and
        # session management only. No dummy driver exception in production.
        assert not ports and not hosted
        for name in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "XAUTHORITY",
                     "STREAMING_LAUNCH_V1", "STREAMING_CORE_SANDBOX"):
            env.pop(name, None)
        env["SDL_VIDEODRIVER"] = "dummy"
        if os.name == "nt":
            env.update(LOCALAPPDATA=str(root / "config"), APPDATA=str(root / "roaming"),
                       PATH=str(backend.resolve().parent) + os.pathsep + env.get("PATH", ""))
            for name in ("SDL2.dll", "SDL3.dll", "libiconv-2.dll"):
                library = backend.parent / name
                if library.is_file():
                    shutil.copy2(library, root)
        if not sandbox_mode:
            env["STREAMING_CORE_SANDBOX"] = "off"

    def seat(role):
        peer = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Peer))
        peer.role, peer.flags, peer.title = role, FEATURE.format(role), "Orbit"
        peer.game, peer.requests, peer.retire = 0, [], False
        peer.generation = "a" * 32
        peer.arrived, peer.release = threading.Event(), threading.Event()
        source = root / role
        source.mkdir()
        protocol["pair"](source, peer, storage_id="tsuki")
        profile, = (source / "config/tsuki").glob("*.pair")
        dest = root / "config/tsuki" / profile.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        profile.write_text(profile.read_text().replace(protocol["HOST"], role))
        if os.name == "nt":
            protect_profile(profile)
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
        if sandbox_mode is None:
            return command("ui-library-v3", address)
        result = subprocess.run([exe, "ui-library-v3", address], env=env, text=True,
                                capture_output=True, timeout=12, check=True)
        assert ("core.client: shared SDK User worker" in result.stderr) == sandbox_mode, result.stderr
        assert ("core.multiseat: core channel" in result.stderr) == sandbox_mode, result.stderr
        return result.stdout

    def refuse(*args):
        before = [len(h.requests) for h in (console, isolated)]
        failed(stream(*args))
        assert before == [len(h.requests) for h in (console, isolated)]

    managed_features = FEATURE.format("console").replace(
        "</VibeshinePlugins>",
        '<Feature provider="multiuser" id="multiseat-managed" client="core.multiseat" '
        'version="1" capability="session-worker"/></VibeshinePlugins>')
    if not ports:
        console.flags = managed_features
    initial = snapshot()
    library = "--library-host=" + initial.splitlines()[0].split()[1]
    if local or not ports:
        assert "multiseat local 0" in initial
    if not ports and sandbox_mode is None:
        # No settings write or console stream before the first isolated request.
        console.release.set()
        first_error = failed(stream("--seat=isolated", "--launch"))
        assert "console is unchanged" in first_error, first_error
        assert console.requests == [("/seat-v1/isolated/launch", ["42"], None)]
        assert not isolated.requests
        console.requests.clear()
        console.release.clear()
        console.arrived.clear()
    if not ports:
        # A cached menu must lose authority when withdrawn, disabled, or
        # replaced by a new instance of the same game.
        console.game = 42
        assert "multiseat local 0 42 " + console.generation in snapshot()

        def quit_game(provider="core.multiseat", generation=console.generation):
            return subprocess.run([exe, "ui-quit-session-v1", address, "42", provider,
                                   generation, initial.splitlines()[0].split()[1]],
                                  env=env, capture_output=True, timeout=12).returncode

        assert quit_game("missing.provider") != 0
        assert quit_game(generation="b" * 32) != 0
        settings(False)
        assert quit_game() != 0
        settings(True)
        console.flags = FEATURE.format("console")
        assert quit_game() != 0
        assert not console.requests and not isolated.requests
        console.flags = managed_features
        assert quit_game() == 0
        assert console.requests == [("/seat-v1/isolated/cancel", None, ["42"])]
        console.requests.clear()
        console.game = 0
        console.flags = FEATURE.format("console")
    settings(False)
    assert "multiseat disabled 0" in snapshot()
    if not ports and sandbox_mode is None:
        refuse(isolated_flag)
    settings(True)
    assert ("multiseat local 0" if local else f"multiseat ready {port}") in snapshot()
    if sandbox_mode is not None:
        isolated.flags = FEATURE.format("console")
        assert f"multiseat incompatible {port}" in snapshot()
        isolated.flags = FEATURE.format("isolated")
        profile = root / "config/tsuki" / f"127.0.0.1_{port}.pair"
        absent = profile.with_suffix(".absent")
        profile.rename(absent)
        assert f"multiseat unpaired {port}" in snapshot()
        absent.rename(profile)
        assert f"multiseat ready {port}" in snapshot()
        assert not console.requests and not isolated.requests
        print("Paired Multiseat discovery, settings restart, session generation, scoped quit, "
              "withdrawal, incompatible and unpaired checks passed")
        return
    if hosted:
        assert local
        def game_id(rows, name, running="0"):
            title = name.encode().hex()
            matches = [row[0] for line in rows.splitlines()
                       if len(row := line.split()) >= 3 and row[0].isdigit() and row[1:3] == [running, title]]
            assert len(matches) == 1, rows
            return matches[0]

        assert not list((root / "config/tsuki").glob("*.pair"))
        assert "Tsuki".encode().hex() not in initial
        for flags in [(), ("--seat=console",), (f"--seat=isolated:{base + 1}",),
                      (isolated_flag, "--launch"), (isolated_flag, "--resume")]:
            failed(stream(*flags))
        listing = snapshot()
        assert listing.splitlines()[0].split()[1] == library.split("=")[1], listing
        assert "meta 0 " in listing and "multiseat local 0" in listing, listing
        assert "Tsuki".encode().hex() not in listing, listing
        app = game_id(listing, "Hosted game")
        viewer = stream(isolated_flag, "--mode=640x480x60", "--bitrate=5000",
                        "--presentation=borderless,1,0", "--grayscale", "--stats")
        try:
            out, err = viewer.communicate(timeout=75)
        except subprocess.TimeoutExpired:
            viewer.kill()
            out, err = viewer.communicate()
            raise AssertionError((out, err))
        assert viewer.returncode == 0 and "live media connection started" in out, (out, err)
        assert "core.grayscale" in err and "Host closed the stream after playback" in out, (out, err)
        totals = re.search(r"video totals: access units (\d+), decoded (\d+), submitted (\d+)", out)
        if env.get("STREAMING_LOCAL_VIDEO_V1"):
            assert "SDK v1 composited first picture" in out, (out, err)
            assert totals and totals.groups()[:2] == ("0", "0") and int(totals[3]) > 30, (out, err)
        else:
            assert totals and min(map(int, totals.groups())) > 0, (out, err)
        # The hosted library now always reflects the worker. The host can
        # still be retiring it when the viewer receives the exit packet.
        start = time.monotonic()
        while True:
            rows = snapshot()
            assert "Tsuki".encode().hex() not in rows and "multiseat local 0" in rows, rows
            if "meta 0 " in rows:
                assert game_id(rows, "Hosted game") == app
                break
            assert game_id(rows, "Hosted game", "1") == app, rows
            assert time.monotonic() - start < 15, rows
            time.sleep(.25)
        print(f"Hosted game status returned to idle after {time.monotonic() - start:.2f}s")
        assert not list((root / "config/tsuki").glob("*.pair"))
        print("Hosted Tsuki kept the console active with Grayscale enabled.", totals[0])
        return
    if ports:
        # Both Amaterasu fixtures intentionally lack a capture device. Each
        # accepted HTTPS launch saves its own resume record before RTSP.
        left = stream(isolated_flag)
        right = stream("--seat=console", "--launch")
        for proc in (left, right):
            out, err = proc.communicate(timeout=40)
            assert proc.returncode > 0 and "requesting video profile" in out, (out, err)
        if local:
            assert len(list((root / "config/tsuki").glob("*.pair"))) == 1
        for index, endpoint in enumerate(ports):
            folder = root / "config/tsuki"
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
    profile = root / "config/tsuki" / f"127.0.0.1_{port}.pair"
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
    # The same paired endpoint now offers a managed worker. After a busy
    # resume the retiring app disappears. Only automatic Play may reselect.
    console.flags = managed_features
    settings(True)
    assert "multiseat local 0" in snapshot()
    console.requests.clear()
    managed = "--seat=isolated"
    launch = ("/seat-v1/isolated/launch", ["42"], None)
    resume = ("/seat-v1/isolated/resume", ["42"], ["42"])
    assert "console is unchanged" in failed(stream(managed, "--launch"))
    assert console.requests == [launch]
    console.game, console.retire = 42, True
    assert "console is unchanged" in failed(stream(managed))
    assert console.requests == [launch, resume, launch, launch]
    assert len(isolated.requests) == 2
    print("Paired Multiseat discovery, concurrent launch, resume, managed retries, scoped quit, refusal and legacy launch passed")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run this test with Python assertions enabled")
    if len(sys.argv) == 3 and sys.argv[2] == "--headless":
        # Exercise identical application behavior and explicit denials in
        # native and default isolated mode without starting a desktop.
        for isolated in (False, True):
            print("isolated" if isolated else "native", flush=True)
            with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
                run(Path(tmp), Path(sys.argv[1]), cleanup, sandbox_mode=isolated)
    elif len(sys.argv) == 6 and sys.argv[2] in ("--fixture", "--hosted"):
        with ExitStack() as cleanup:
            run(Path(sys.argv[3]), Path(sys.argv[1]), cleanup, tuple(map(int, sys.argv[4:])), sys.argv[2] == "--hosted")
    else:
        with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
            run(Path(tmp), Path(sys.argv[1]), cleanup)
