#!/usr/bin/env python3
"""Exercise SDK media providers with the Tsuki backend."""
import os
from pathlib import Path
import runpy

if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    target = Path(os.environ.get("CARGO_TARGET_DIR", root / "target"))
    suite = runpy.run_path(str(root / "sdk/runtime/tests/test-media-providers.py"))
    suite["main"](target / "debug" / ("moonlight-7.exe" if os.name == "nt" else "moonlight-7"))
