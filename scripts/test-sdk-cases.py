#!/usr/bin/env python3
"""Run all 38 SDK cases with Tsuki defaults."""
from functools import partial
import os
from pathlib import Path
import runpy

root = Path(__file__).resolve().parents[1]
target = Path(os.environ.get("CARGO_TARGET_DIR", root / "target"))
suite = runpy.run_path(str(root / "sdk/runtime/tests" / Path(__file__).name))
Peer = suite["Peer"]
FIXTURE = suite["FIXTURE"].copy()
FIXTURE["pair"] = partial(FIXTURE["pair"], storage_id="moonlight-7")
main = partial(suite["main"], target / "debug/moonlight-7", "moonlight-7")

if __name__ == "__main__":
    main()
