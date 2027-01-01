"""Exercise a reviewed library contributor with synthetic titles and PC.

Pass the Tsuki companion (or Linux modular package directory) and the SDK
groups example library_view. On Linux, --launcher adds linked and isolated
Qt tests with test-launcher-actions.
Only built test artifacts should be used. No production review is approved.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import time


def pin(path):
    digest = hashlib.sha256()
    with path.open("rb") as image:
        for block in iter(lambda: image.read(64 * 1024), b""):
            digest.update(block)
    return {"path": str(path), "sha256": digest.hexdigest()}


def stage_worker(root, image, name="library-view"):
    installed = root / "view.worker"
    manifest = root / "view.json"
    review = root / "review.json"
    shutil.copy2(image, installed)
    manifest.write_text(json.dumps({
        "plugin": {"source": "https://github.com/example/" + name, "version": "1.0.0",
                   "provides": {"streaming.library": "1.0.0"}},
        "kind": "worker", "descriptor": {"id": "streaming.library", "major": 1,
                                          "minor": 0, "operations": ["project"]},
    }))
    review.write_text(json.dumps({"version": 1, "name": "display", "installations": [{
        "id": name, "revision": 1, "manifest": pin(manifest),
        "image": pin(installed), "entries": ["project"],
    }]}))
    return review


def profile(home, mode):
    home.mkdir()
    return dict(os.environ, HOME=str(home), APPDATA=str(home), LOCALAPPDATA=str(home),
                TEMP=str(home), TMP=str(home), XDG_CONFIG_HOME=str(home / "config"),
                XDG_CACHE_HOME=str(home / "cache"), XDG_DATA_HOME=str(home / "data"),
                STREAMING_CORE_SANDBOX="on" if mode == "worker" else "off",
                SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")


def exercise(backend, review):
    root = review.parent
    env = profile(root / "operator", "worker")
    command = [backend, "plugins", "peers-v1"]

    def run(args, rows=None, approved=True):
        result = subprocess.run(command + args, cwd=root, env=env, capture_output=True,
                                input=json.dumps(rows).encode(), timeout=15)
        if approved:
            assert not result.returncode, result
            return json.loads(result.stdout)
        assert result.returncode and not result.stdout, result

    # The test controls all inputs to the review. An operator must inspect
    # and independently approve a real deployment and the precise title scope.
    summary = run(["inspect", review])
    receipt = summary["receipt"]
    assert summary["application"] == "tsuki" and len(receipt) == 64, summary
    (root / "receipt").write_text(receipt)
    request = ["library", review, receipt]
    rows = [{"title": "Co-op: Maze", "running": False},
            {"title": "Tools: Settings", "running": False},
            {"title": "Tools: Active", "running": True}]
    expected = [{"alias": "Maze", "order": -10, "visible": True},
                {"alias": None, "order": 0, "visible": False},
                {"alias": None, "order": 0, "visible": True}]
    assert run(request, rows) == expected
    run(["library", review, "0" * 64], rows, False)
    for bad in ([], rows * 22, [dict(rows[0], host="no")], [dict(rows[0], title="bad\nentry")]):
        run(request, bad, False)
    image = root / "view.worker"
    original = image.read_bytes()
    image.write_bytes(original + b"X")
    run(request, rows, False)
    image.write_bytes(original)
    # Reuse the same unmodified executable in a second distinct installation.
    # Both approvals are local to this disposable profile.
    second = root / "second"
    second.mkdir()
    other = stage_worker(second, image, "library-view-two")
    other_receipt = run(["inspect", other])["receipt"]
    assert receipt != other_receipt
    (second / "receipt").write_text(other_receipt)
    combined = request + ["and", other, other_receipt]
    assert run(combined, rows) == expected
    run(request + ["and", other, receipt], rows, False)
    run(request + ["and", other, "0" * 64], rows, False)
    run(request + ["and", review, receipt], rows, False)
    run(request + ["and"], rows, False)
    changed = second / "view.worker"
    changed.write_bytes(original + b"X")
    run(combined, rows, False)
    assert run(request, rows) == expected
    changed.write_bytes(original)
    assert run(combined, rows) == expected
    batch = list(combined)
    for index in range(3, 10):
        directory = root / f"batch-{index}"
        directory.mkdir()
        entry = stage_worker(directory, image, f"library-view-{index}")
        batch.extend(["and", entry, run(["inspect", entry])["receipt"]])
        if index == 8:
            assert run(batch, rows) == expected
    run(batch, rows, False)
    print("PASS eight approved display workers and explicit refusal of a ninth", flush=True)
    print("PASS independent library approvals, duplicate and stale refusal, atomic failure and recovery", flush=True)
    # Even an explicit opt-out from core isolation cannot change this user
    # worker into native code. The example refuses a non-worker environment.
    env["STREAMING_CORE_SANDBOX"] = "off"
    assert run(request, rows) == expected
    assert run(combined, rows) == expected
    print("PASS reviewed display worker, scoped rows, active game, stale receipt, replaced image,"
          " bad input and core opt-out", flush=True)


def exercise_qt(root, executable):
    tests = Path(__file__).resolve().parent
    core = root / "core-plugins"
    core.mkdir()
    launcher = root / "launcher"
    shutil.copy2(executable, launcher)
    provider = core / "core.host-provider.launcher-test.so"
    sdk = tests.parents[2] / "sdk/client/include"
    subprocess.run(["cc", "-std=c11", "-shared", "-fPIC", "-Wl,-z,defs", "-Wall", "-Wextra",
                    "-Werror", "-DTEST_LIBRARY_VIEW", "-I", sdk, tests / "launcher_provider.c",
                    "-o", provider], check=True)
    for slot in ("host-provider", "session-provider"):
        row = {"id": "core." + slot + ".launcher-test", "contract": slot + "/1", "name": slot}
        if slot == "session-provider":
            row["library"] = provider.stem
        (core / (slot + ".json")).write_text(json.dumps(row))
    name = "core.launcher-ui.library-view"
    (core / "launcher-ui.json").write_text(json.dumps({
        "id": name, "name": "Display example", "contract": "launcher-ui/1"}))
    shutil.copyfile(tests / "launcher_view.qml", root / "Main.qml")
    shutil.copyfile(tests.parent / "GameList.qml", root / "GameList.qml")
    for file in ("Main.qml", "GameList.qml"):
        os.utime(root / file, (0, 0))
    qrc = root / "view.qrc"
    qrc.write_text('<RCC><qresource prefix="/"><file>Main.qml</file>'
                   '<file>GameList.qml</file></qresource></RCC>')
    rcc = Path(subprocess.check_output(["qmake6", "-query", "QT_HOST_LIBEXECS"], text=True).strip()) / "rcc"
    scene = core / (name + ".rcc")
    subprocess.run([rcc, "--binary", qrc, "-o", scene], check=True)
    print("Scene", pin(scene)["sha256"], "provider", pin(provider)["sha256"], flush=True)
    for mode in ("worker", "linked"):
        env = profile(root / mode, mode)
        env.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   TEST_SCENE=mode, TEST_PHASE="view", REAL_TEST_PROVIDER="1")
        print(mode, flush=True)
        subprocess.run([launcher], env=env, cwd=root, check=True, timeout=45)


def measure(root, count):
    """Linux command cost for the two companion calls, excluding Qt work."""
    import select
    env = profile(root / "measure", "worker")
    receipt = (root / "receipt").read_text()

    def timed(args, data=b""):
        with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as errors:
            start = time.monotonic_ns()
            with subprocess.Popen([root / "tsuki", *args], cwd=root, env=env, stdin=subprocess.PIPE,
                                  stdout=output, stderr=errors) as process:
                process.stdin.write(data)
                process.stdin.close()
                pidfd = os.pidfd_open(process.pid)
                try:
                    if not select.select([pidfd], [], [], 15)[0]:
                        process.kill()
                        raise TimeoutError(args)
                    _, status, used = os.wait4(process.pid, 0)
                    process.returncode = os.waitstatus_to_exitcode(status)
                finally:
                    os.close(pidfd)
            elapsed = time.monotonic_ns() - start
            if process.returncode:
                errors.seek(0)
                raise RuntimeError(errors.read(2048).decode("utf-8", "replace"))
            output.seek(0)
            reply = output.read()
            return json.loads(reply), {"wall_us": elapsed // 1000,
                                       "cpu_us": round((used.ru_utime + used.ru_stime) * 1e6),
                                       "max_rss_kib": used.ru_maxrss,
                                       "request_bytes": len(data), "reply_bytes": len(reply)}

    samples = {"base": [], "view": []}
    for iteration in range(count + 1):
        for enabled in ([False, True] if iteration % 2 else [True, False]):
            source, library = timed(["ui-library-v3", "demo:7"])
            assert source["identity"] == "a" and len(source["apps"]) == 5
            sample = {"library": library}
            if enabled:
                apps = {app["id"]: app for app in source["apps"]}
                data = [{"title": apps[key]["name"], "running": apps[key]["running"]}
                        for key in ("43", "42", "44")]
                result, overhead = timed(["plugins", "peers-v1", "library", root / "review.json", receipt],
                                         json.dumps(data, separators=(",", ":")).encode())
                assert not result[0]["visible"] and result[1]["alias"] == "Maze" and result[2]["visible"]
                sample["projection"] = overhead
            if iteration:
                samples["view" if enabled else "base"].append(sample)
    for variant, rows in samples.items():
        medians = {key: statistics.median(sum(phase[key] for phase in row.values()) for row in rows)
                   for key in ("wall_us", "cpu_us", "request_bytes", "reply_bytes")}
        medians["max_rss_kib"] = statistics.median(max(phase["max_rss_kib"] for phase in row.values())
                                                   for row in rows)
        print(json.dumps({"variant": variant, "medians": medians, "samples": rows}), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("backend", type=Path)
    parser.add_argument("worker", type=Path)
    parser.add_argument("--launcher", type=Path)
    parser.add_argument("--measure", type=int, choices=range(3, 32),
                        help="Linux only, interleaved command timings per mode after a warmup")
    args = parser.parse_args()
    if args.measure and (not args.launcher or not hasattr(os, "pidfd_open")):
        parser.error("--measure requires --launcher and Linux with pidfd support")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        (root / "portable.dat").touch()
        backend = root / ("tsuki.exe" if os.name == "nt" else "tsuki")
        if args.backend.is_dir():
            for name in ("active", "bundled", "libexec"):
                shutil.copytree(args.backend / name, root / name)
            for name in ("components.json", "streaming-runtime", "tsuki"):
                shutil.copy2(args.backend / name, root / name)
            print("Modular runtime", pin(root / "streaming-runtime")["sha256"], flush=True)
        else:
            shutil.copy2(args.backend, backend)
        print("Companion", pin(backend)["sha256"], "worker", pin(args.worker)["sha256"], flush=True)
        review = stage_worker(root, args.worker)
        exercise(backend, review)
        if args.launcher:
            exercise_qt(root, args.launcher)
        if args.measure:
            measure(root, args.measure)


if __name__ == "__main__":
    main()
