#!/usr/bin/env bash
set -euo pipefail
if [[ -n ${MOONLIGHT_COMMON_CHECKOUT:-} && $MOONLIGHT_COMMON_CHECKOUT != /* ]]; then
    export MOONLIGHT_COMMON_CHECKOUT="$(cd "$(dirname "$0")/.." && pwd)/$MOONLIGHT_COMMON_CHECKOUT"
fi
exec bash "$(dirname "$0")/../sdk/scripts/test-dualsense-feedback.sh" "$@"
