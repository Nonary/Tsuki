#!/usr/bin/env bash
# Run the SDK's isolated GameStream checks with Tsuki's application identity.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
target=$(realpath -m -- "${CARGO_TARGET_DIR:-target}")
CARGO_TARGET_DIR="$target" cargo build --workspace --locked --offline
export CARGO_TARGET_DIR="$target"
exec bash sdk/runtime/tests/check-live-video.sh --client "$target/debug/moonlight-7" moonlight-7 Tsuki "$@"
