#!/usr/bin/env python3
"""Run the shared protocol suite with the Tsuki backend."""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
subprocess.run([sys.executable, root / "sdk/runtime/tests/test-stream-providers.py",
                root / "target/debug/moonlight-7"], check=True)
