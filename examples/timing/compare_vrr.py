"""Compare two VRR runs, one presentation-timing/1 JSONL file per session."""
import argparse
import json
import math
from statistics import mean


def report(path):
    # Snapshots overlap. Count an epoch/frame only once, but allow a later
    # snapshot to supply the matched display event missing from the first.
    buffers, errors = {}, {}
    modes = set()
    with open(path, encoding="utf-8") as source:
        for line in source:
            s = json.loads(line)
            if s.get("contract") != "presentation-timing/1" or not s.get("vrr_policy"):
                continue
            modes.add((s["presenter"], s["stream_fps"], s["output_mode_hz"]))
            for f in s.get("graph_frames", []):
                key = (s["epoch"], f["frame"])
                buffers[key] = f["buffer_us"]
                if f["display_kind"] == 1 and f["display_interval_us"] and f["target_interval_us"]:
                    errors[key] = abs(f["display_interval_us"] - f["target_interval_us"])
    print(path)
    for presenter, fps, hz in sorted(modes):
        print(f"  {presenter}, stream {fps} FPS, output {hz} Hz")
    if not buffers:
        print("  No adaptive VRR graph frames")
        return
    print(f"  Mean applied input buffer: {mean(buffers.values()) / 1000:.3f} ms ({len(buffers)} frames)")
    if errors:
        p95 = sorted(errors.values())[math.ceil(.95 * len(errors)) - 1]
        print(f"  Absolute display vs target interval error: mean {mean(errors.values()) / 1000:.3f} ms, "
              f"p95 {p95 / 1000:.3f} ms ({len(errors)} matched intervals)")
    else:
        print("  No matched display intervals (CPU/refresh references are not display events)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline")
    parser.add_argument("learned")
    args = parser.parse_args()
    report(args.baseline)
    report(args.learned)
