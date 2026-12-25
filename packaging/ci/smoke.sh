#!/usr/bin/env bash
set -euo pipefail
bin=$1
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}" QT_QUICK_BACKEND=software QT_FORCE_STDERR_LOGGING=1
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
"$bin/moonlight-7" fixture
"$bin/moonlight-7" plugins check-media
fixture=$(dirname "$0")/../../client/assets/sweep-720p.h264au
"$bin/moonlight-7" video-fixture "$fixture" 2>&1 |
    awk '{ print } /video totals: access units 60, decoded 60, submitted 60/ { ok=1 } END { exit !ok }'
if [[ $(uname) == Linux ]]; then
    "$bin/moonlight-7" plugins check-pacing --require-timing-proposals
    "$bin/Moonlight7" --smoke-test
    "$bin/Moonlight7" --test-plugin-settings
else
    # macOS has no system timeout command. Bound each GUI process separately.
    python3 - "$bin/Moonlight7" <<'PYTHON'
import subprocess
import sys
for mode in ("--smoke-test", "--test-plugin-settings"):
    subprocess.run([sys.argv[1], mode], timeout=60, check=True)
PYTHON
fi
