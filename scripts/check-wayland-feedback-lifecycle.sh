#!/usr/bin/env bash
set -euo pipefail
exec bash "$(dirname "$0")/../sdk/scripts/check-wayland-feedback-lifecycle.sh" "$@"
