#!/usr/bin/env bash
# Run the real plugin-library scene and backend against a disposable HTTPS publisher.
# With an output directory, save the frames from the successful run there.
set -euo pipefail
if [[ $# -gt 1 ]]; then echo "Usage: $0 [SCREENSHOT_DIRECTORY]" >&2; exit 2; fi
root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:+$(realpath -m "$1")}
work=$(mktemp -d -t tsuki-library-live.XXXXXX)
pid=
cleanup() {
    # Optional unverified frames for diagnosing failures; never published by default.
    if [[ -n ${STREAMING_LIVE_SCRATCH_FRAMES:-} ]]; then
        mkdir -p -- "$STREAMING_LIVE_SCRATCH_FRAMES"
        find "$work/png" -name '*.png' -exec cp -- {} "$STREAMING_LIVE_SCRATCH_FRAMES" \; 2>/dev/null || :
    fi
    if [[ -n $pid ]]; then kill "$pid" 2>/dev/null || :; wait "$pid" 2>/dev/null || :; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
backend=${STREAMING_LIVE_BACKEND:-$root/target/debug/tsuki}
if [[ -z ${STREAMING_LIVE_BACKEND:-} ]]; then (cd "$root" && cargo build --locked -p tsuki); fi
build=$(realpath -m "${STREAMING_LIVE_BUILD:-$work/build}")
mkdir -p "$build" "$work/png" "$work/home" "$work/repo" "$work/backend"
mkdir -m 700 "$work/runtime"
(cd "$build" && qmake6 "$root/ui/windows/tests/plugin_library_live.pro" && make -s -j"${JOBS:-4}")
# No adjacent portable marker, real home, pre-existing profiles, settings or pad.
cp "$backend" "$work/backend/tsuki"
export STREAMING_FIXTURE_BACKEND="$work/backend/tsuki" STREAMING_FIXTURE_REPO="$work/repo"
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/config" XDG_DATA_HOME="$work/home/data" XDG_STATE_HOME="$work/home/state" XDG_CACHE_HOME="$work/home/cache" XDG_RUNTIME_DIR="$work/runtime"
export LC_ALL=C.UTF-8 TZ=UTC QT_QUICK_CONTROLS_STYLE=Basic QT_SCALE_FACTOR=1 QT_FONT_DPI=96
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS QT_SCREEN_SCALE_FACTORS ALL_PROXY all_proxy HTTPS_PROXY https_proxy HTTP_PROXY http_proxy
export NO_PROXY=127.0.0.1 QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
python3 "$root/client/tests/support/https_repository.py" "$STREAMING_FIXTURE_REPO" >"$work/repo.log" 2>&1 & pid=$!
for ((i=0; i<200; i++)); do
    [[ -s "$work/repo/url" ]] && break
    if ! kill -0 "$pid" 2>/dev/null; then cat "$work/repo.log" >&2; exit 1; fi
    sleep .05
done
[[ -s "$work/repo/url" ]] || { cat "$work/repo.log" >&2; echo 'Publisher did not start' >&2; exit 1; }
export SSL_CERT_FILE="$work/repo/ca.pem"
STREAMING_FIXTURE_URL=$(cat "$work/repo/url"); export STREAMING_FIXTURE_URL
(cd "$work/png" && "$build/plugin-library-live" -input "$root/ui/windows/tests/PluginLibraryLive.qml" 2>&1 | tee "$work/test.log")
# Restart the packaged UI under the same isolated profile. Only the active
# launcher binding and RCC are present for each run.
scene="$work/backend/core-plugins"
mkdir -p "$scene"
theme_test() {
    cp "$1" "$scene/launcher-ui.json"
    local id
    id=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["id"])' "$1")
    "$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary "$2" -o "$scene/$id.rcc"
    "$build/plugin-library-live" -input "$root/ui/windows/tests/LauncherThemesLive.qml" \
        "LauncherThemesLive::test_$3" 2>&1 | tee -a "$work/test.log"
    rm "$scene/$id.rcc"
}
stock="$root/ui/windows"
gallery="$root/examples/providers/gallery"
theme_test "$stock/core-ui/launcher-ui.json" "$stock/ui.qrc" tsuki
theme_test "$gallery/launcher-ui.json" "$gallery/scene.qrc" gallery
theme_test "$gallery/launcher-ui.json" "$gallery/scene.qrc" gallery_restart
if grep -E 'QWARN|ReferenceError:|TypeError:|Binding loop' "$work/test.log"; then
    echo 'Unexpected Qt warning in live plugin test' >&2; exit 1
fi
if [[ -n $out ]]; then
    printf 'Captured with %s (Rust companion), %s (Qt runner) SHA-256\n' \
        "$(sha256sum "$STREAMING_FIXTURE_BACKEND" | cut -d' ' -f1)" "$(sha256sum "$build/plugin-library-live" | cut -d' ' -f1)"
    mkdir -p -- "$out"
    cp -- "$work/png"/*.png "$out/"
    printf 'Wrote verified live plugin frames to %s\n' "$out"
fi
