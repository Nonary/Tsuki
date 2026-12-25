#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash sdk/scripts/replay-whole-frame.sh "$@"
