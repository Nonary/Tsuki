#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash sdk/scripts/check-stream-mode.sh client/Cargo.toml "$@"
