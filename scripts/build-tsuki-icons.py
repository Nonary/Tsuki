#!/usr/bin/env python3
"""Generate every Tsuki icon from the approved transparent Midnight Indigo PNG."""
import argparse
from functools import cache
from pathlib import Path
from struct import pack
from subprocess import check_output

root = Path(__file__).resolve().parents[1]
assets = root / "ui/windows/assets"
setup = root / "packaging/windows/setup"


@cache
def crest(size):
    # Export each density directly from the master, including the smallest ICO frames.
    return check_output(["magick", assets / "tsuki-ink.png", "-filter", "Lanczos",
                         "-resize", f"{size}x{size}", "-strip", "PNG32:-"])


def windows_icon():
    sizes = (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)
    directory = pack("<HHH", 0, 1, len(sizes))
    payload = bytearray()
    for size in sizes:
        png = crest(size)
        offset = 6 + 16 * len(sizes) + len(payload)
        # ICO encodes a 256px dimension as zero.
        directory += pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(png), offset)
        payload.extend(png)
    return directory + payload


def mac_icon():
    chunks = bytearray()
    for code, size in zip((b"icp4", b"icp5", b"icp6", b"ic07", b"ic08", b"ic09", b"ic10"),
                          (16, 32, 64, 128, 256, 512, 1024)):
        png = crest(size)
        chunks.extend(pack(">4sI", code, 8 + len(png)) + png)
    return pack(">4sI", b"icns", 8 + len(chunks)) + chunks


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail on missing or stale outputs")
    args = parser.parse_args()
    ico = windows_icon()
    outputs = {assets / "tsuki.png": crest(256), setup / "mark.png": crest(256),
               assets / "Tsuki.ico": ico, setup / "brand.ico": ico,
               assets / "Tsuki.icns": mac_icon()}
    for path, data in outputs.items():
        if path.is_file() and path.read_bytes() == data:
            continue
        if args.check:
            raise SystemExit(f"Stale or missing icon: {path}")
        path.write_bytes(data)
