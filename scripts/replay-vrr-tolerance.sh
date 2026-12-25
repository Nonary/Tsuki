#!/usr/bin/env bash
set -euo pipefail
exec bash "$(dirname "$0")/../sdk/scripts/replay-vrr-tolerance.sh" "$@"
