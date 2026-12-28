#!/usr/bin/env python3
"""Test SDK module replacement with the Tsuki backend and optional Qt launcher."""
import argparse
from pathlib import Path
import runpy
import tempfile

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("--qt", type=Path, help="Qt build directory containing only the launcher binding")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    suite = runpy.run_path(str(root / "sdk/runtime/tests/test-module-updates.py"))
    with tempfile.TemporaryDirectory() as directory:
        suite["check"](Path(directory), args.backend, args.qt / "tsuki-launcher" if args.qt else None)
