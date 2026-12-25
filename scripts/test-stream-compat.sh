#!/usr/bin/env bash
set -euo pipefail
exec bash "$(dirname "$0")/../sdk/scripts/test-stream-compat.sh" "$@"
