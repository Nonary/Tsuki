#!/usr/bin/env python3
"""Package the launcher crest as PNG-backed Windows and macOS icons."""
from pathlib import Path
from struct import pack
from subprocess import check_output


def crest(size):
    return check_output(["rsvg-convert", "-w", str(size), "-h", str(size), assets / "tsuki.svg"])


assets = Path(__file__).resolve().parents[1] / "ui/windows/assets"
sizes = (16, 24, 32, 48, 64, 128, 256)
directory = pack("<HHH", 0, 1, len(sizes))
payload = bytearray()
for size in sizes:
    png = crest(size)
    offset = 6 + 16 * len(sizes) + len(payload)
    # ICO encodes a 256px dimension as zero.
    directory += pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(png), offset)
    payload.extend(png)
(assets / "Tsuki.ico").write_bytes(directory + payload)

chunks = bytearray()
for code, size in zip((b"icp4", b"icp5", b"icp6", b"ic07", b"ic08", b"ic09", b"ic10"),
                      (16, 32, 64, 128, 256, 512, 1024)):
    png = crest(size)
    chunks.extend(pack(">4sI", code, 8 + len(png)) + png)
(assets / "Tsuki.icns").write_bytes(pack(">4sI", b"icns", 8 + len(chunks)) + chunks)
