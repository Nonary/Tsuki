#!/usr/bin/env python3
"""Compare identical Gamepad UI gestures in two Linux Qt worker builds."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import tempfile
import time


def measure(binary, package, home):
    env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
               XDG_CACHE_HOME=str(home / "cache"), XDG_DATA_HOME=str(home / "data"),
               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
    with tempfile.TemporaryFile() as log:
        # The C++ test has its own 20 s fixture deadline. wait4 reports CPU
        # time and the largest process RSS, never a sum of shared mappings.
        start = time.monotonic()
        with subprocess.Popen([binary, package], cwd=home, env=env, stdout=log, stderr=log) as child:
            _, status, usage = os.wait4(child.pid, 0)
            child.returncode = os.waitstatus_to_exitcode(status)
        elapsed = time.monotonic() - start
        log.seek(0)
        output = log.read(65536).decode("utf-8", "replace")
        if child.returncode or "PASS isolated Gamepad UI" not in output:
            raise RuntimeError(f"Worker fixture returned {child.returncode}\n{output}")
        row = {key: int(value) for key, value in re.findall(r"([a-z0-9_]+)=([0-9]+)", output)}
        keys = {"library_us", "launch_us", "rgb32_frames", "unchanged", "pixel_bytes"}
        if set(row) != keys or row["pixel_bytes"] != row["rgb32_frames"] * 1280 * 720 * 4:
            raise ValueError("Build the same instrumented test_gamepad_launcher.cpp against both workers")
        row.update(max_rss_kib=usage.ru_maxrss, cpu_ms=round(1000 * (usage.ru_utime + usage.ru_stime), 1),
                   wall_ms=round(1000 * elapsed, 1))
        return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("current", type=Path)
    parser.add_argument("package", type=Path)
    parser.add_argument("--migrated", type=Path)
    parser.add_argument("--runs", type=int, default=7, choices=range(3, 32))
    args = parser.parse_args()
    entries = {"baseline": (args.baseline, args.package), "current": (args.current, args.package)}
    if args.migrated:
        entries["migrated"] = (args.current, args.migrated)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        results = {}
        for key, (binary, package) in entries.items():
            scene = json.loads((package / "launcher-ui.json").read_text())
            resource = package / (scene["id"] + ".rcc")
            results[key] = {"sha256": hashlib.sha256(resource.read_bytes()).hexdigest(), "samples": []}
            (root / key).mkdir()
        names = list(entries)
        for iteration in range(args.runs + 1):
            for name in names:
                binary, package = entries[name]
                row = measure(binary.resolve(), package.resolve(), root / name)
                if iteration:
                    results[name]["samples"].append(row)
            names = names[1:] + names[:1]
        for result in results.values():
            rows = result["samples"]
            result["median"] = {key: statistics.median(row[key] for row in rows) for key in rows[0]}
        print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
