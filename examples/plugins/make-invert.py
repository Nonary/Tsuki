"""Write an unsigned luma inversion module to a NEW output directory."""
import argparse
from pathlib import Path
import struct

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
args = parser.parse_args()
args.directory.mkdir()
(args.directory / "module.m7").write_bytes(
    b"moonlight7-module/1\npost-process/luma-lut/1\nexample.invert\n"
    + bytes(reversed(range(256)))
    + struct.pack("<1024H", *reversed(range(1024)))
)
