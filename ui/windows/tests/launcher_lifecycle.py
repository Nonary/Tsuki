#!/usr/bin/python3
"""Synthetic companion for test_launcher_actions.py --lifecycle. No forwarding."""
import json
import os
from pathlib import Path
import socket
import sys
import time

home = Path(os.environ["HOME"]) if sys.platform == "win32" else Path.home()
phase = os.environ["TEST_PHASE"]
assert phase in ("cancel", "mismatch", "lifecycle")
assert home.parent == Path(__file__).resolve().parent
if sys.platform == "win32":
    assert home == Path(os.environ["TSUKI_BRIDGE_FIXTURE"])
else:
    assert [name for _, name in socket.if_nameindex()] == ["lo"]
cmd, *args = sys.argv[1:]
ep = "192.0.2.4"
generation = "0123456789abcdef0123456789abcdef"


def record(event):
    (home / event).touch(exist_ok=False)


if cmd == "plugins" and args == ["manage", "state"]:
    print(json.dumps({"ok": True, "code": "ok", "message": "", "state": {
        "installed": [], "available": [], "repositories": [], "providers": []}}))
elif cmd == "discover" and not args:
    record("scanning")
    if phase == "cancel":
        time.sleep(12)
    print(json.dumps({"hosts": [{"address": "192.0.2.8", "name": "Candidate"}]}))
elif cmd == "ui-pair-v1" and args == [ep]:
    record("pairing")
    print("Enter PIN 8765 on the verified host now", file=sys.stderr)
    print("ui-pair-qr", "01" * 220 + "0", file=sys.stderr, flush=True)
    sys.stdin.buffer.read()
    record("paired")
elif cmd == "ui-status-v1" and args == [ep]:
    print("paired 61")
elif cmd == "ui-calibration-v1" and args == ["bandwidth", ep, "61", "60", "1"]:
    print("probe 100000 125", flush=True)
    record("calibrating")
    sys.stdin.buffer.read()
    record("stopped")
elif cmd == "ui-library-v3" and args == [ep]:
    with (home / "libraries").open("a", newline="\n") as log:
        print(ep, file=log)
    print("host", "62" if phase == "mismatch" else "61", "5043 0")
    print("meta 42 48084 1 1    " + b"02:12:34:56:78:9a".hex() + " 1")
    print("multiseat local 0 43", generation)
    print("42 1 41")
    print("43 0 42")
elif cmd == "ui-cover-v2" and args in ([ep, "42", "61"], [ep, "43", "61"]):
    sys.exit(1)  # no cover, separately covered by --routes
elif cmd == "probe" and args == [ep]:
    print('unverified host: "secret", ID "private", state "busy", app 42, version "2.6", HTTPS port 47984, paired true')
elif cmd == "demo-video" and args == ["--stats"]:
    record("demo")
elif cmd == "sleep" and args == [ep, "61"]:
    record("sleep")
elif cmd == "ui-operation-v1" and args == [ep, "61"] and json.load(sys.stdin) == {"operation": "sample"}:
    record("reading")
    time.sleep(12)
    record("read")
    print(json.dumps({"status": 200, "body": "ff"}))
elif cmd == "stream" and args[:3] == [ep, "42", "--resume"]:
    assert args.count("--library-host=61") == args.count("--launcher-pipe") == 1
    record("streaming")
    print("live media connection started", flush=True)
    sys.stdin.buffer.read()
    record("local")
elif cmd == "ui-quit-session-v1" and args == [ep, "42", "61"]:
    record("console-quit")
elif cmd == "ui-quit-session-v1" and args == [ep, "43", "core.multiseat", generation, "61"]:
    record("seat-quit")
else:
    record("unexpected-command")
    sys.exit(1)
