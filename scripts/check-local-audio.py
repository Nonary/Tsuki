#!/usr/bin/env python3
"""Compatibility entry point for SDK audio validation."""
from pathlib import Path
import runpy

if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    runpy.run_path(str(root / "sdk/runtime/tests/check-local-audio.py"), run_name="__main__")
