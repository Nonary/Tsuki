"""Example: report observed flip cadence without substituting CPU submit times.
Usage: python read.py capture.jsonl (or pipe JSON Lines to stdin).
"""
import fileinput
import json

for line in fileinput.input():
    sample = json.loads(line)
    if sample.get("contract") != "presentation-timing/1":
        continue
    flip = sample["independent_flip_interval"]
    timing = (f'{flip["median_us"] / 1000:.2f} ms median, '
              f'{flip["p95_us"] / 1000:.2f} ms p95' if flip else "not observed")
    print(f'{sample["presenter"]}: flip interval {timing}')
