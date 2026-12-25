#!/usr/bin/env python3
"""Run the SDK's toolkit-independent settings example."""
from pathlib import Path
import runpy

if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    runpy.run_path(str(root / "sdk/client/examples/providers/settings.py"), run_name="__main__")
