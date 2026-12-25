#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash sdk/scripts/test-vrr-buffer.sh "$@"
