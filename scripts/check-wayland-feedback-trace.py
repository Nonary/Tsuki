#!/usr/bin/env python3
"""Check a synthetic fixture's combined WAYLAND_DEBUG and Moonlight trace."""

from dataclasses import dataclass
from pathlib import Path
import re
import sys


@dataclass
class Request:
    surface: int
    frame: int | None = None
    attached: bool = False
    committed: bool = False
    terminal: str | None = None
    values: tuple[int, ...] = ()


def require(condition, description):
    if not condition:
        raise ValueError(description)


def verify(lines):
    active = {}
    next_commit = {}
    frames = set()
    clock = None
    raw_clock = None
    totals = None
    results = {"presented": 0, "discarded": 0}
    flags_seen = set()
    for line in lines:
        if match := re.search(r"wp_presentation#\d+\.clock_id\((\d+)\)", line):
            raw_clock = int(match[1])
        elif match := re.search(r"\[wayland\] compositor clock=(\d+)", line):
            clock = int(match[1])
            require(clock == raw_clock, "Compositor clock report does not match wire")
        elif match := re.search(
            r"-> wp_presentation#\d+\.feedback\(wl_surface#(\d+), new id wp_presentation_feedback#(\d+)\)", line
        ):
            surface, proxy = map(int, match.groups())
            require(surface not in next_commit and proxy not in active, "Overlapping commit or reused live proxy")
            active[proxy] = next_commit[surface] = Request(surface)
        elif match := re.search(r"\[wayland\] requested frame=(\d+) surface=(\d+) feedback=(\d+)", line):
            frame, surface, proxy = map(int, match.groups())
            request = active[proxy]
            require(frame not in frames and request.surface == surface and request.frame is None,
                    "Invalid frame-to-proxy attribution")
            request.frame = frame
            frames.add(frame)
        elif match := re.search(r"-> wl_surface#(\d+)\.attach\(([^,]+),", line):
            surface = int(match[1])
            if surface in next_commit:
                next_commit[surface].attached = match[2].startswith("wl_buffer#")
        elif match := re.search(r"-> wl_surface#(\d+)\.commit\(", line):
            if request := next_commit.pop(int(match[1]), None):
                require(request.frame is not None and request.attached,
                        f"Frame {request.frame} feedback was followed by a commit without a buffer attachment")
                request.committed = True
        elif match := re.search(r"wp_presentation_feedback#(\d+)\.(presented|discarded)\(([^)]*)\)", line):
            request = active[int(match[1])]
            require(request.committed and request.terminal is None, "Wire terminal without a unique committed frame")
            request.terminal = match[2]
            if match[3]:
                request.values = tuple(map(int, match[3].split(",")))
        elif match := re.search(r"\[wayland\] (presented|discarded) frame=(\d+) feedback=(\d+)(.*)", line):
            result, frame, proxy = match[1], int(match[2]), int(match[3])
            request = active.pop(proxy)
            require(request.frame == frame and request.terminal == result, "Result differs from wire terminal")
            if result == "presented":
                values = {key: int(value, 0) for key, value in re.findall(r"(\w+)=(0x[\da-f]+|\d+)", match[4])}
                hi, lo, nsec, refresh, seq_hi, seq_lo, flags = request.values
                require(values == {"clock": clock, "seconds": hi << 32 | lo, "nanoseconds": nsec,
                                   "refresh_ns": refresh, "sequence": seq_hi << 32 | seq_lo, "flags": flags},
                        f"Presentation values differ from wire for frame {frame}")
                flags_seen.add(flags)
            results[result] += 1
        elif "[wayland] totals" in line:
            totals = {key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", line)}
    require(totals and results["presented"], "Missing compositor presentation evidence")
    require(not next_commit, "A numbered request did not reach a buffer commit")
    require(totals["requested"] == len(frames) and totals["pending_disposed"] == len(active)
            and all(totals[kind] == count for kind, count in results.items()),
            "Final feedback accounting did not reconcile")
    print(f"Verified {len(frames)} numbered requests against their next buffer commits, "
          f"{results['presented']} presented, {results['discarded']} discarded, "
          f"{len(active)} pending disposed, clock={clock}, flags={sorted(flags_seen)}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: check-wayland-feedback-trace.py COMBINED-TRACE")
    verify(Path(sys.argv[1]).read_text().splitlines())
