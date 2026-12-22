#!/usr/bin/env bash
# Render the real launcher with offline test services and no physical display or GPU.
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY [UI_WINDOWS_SOURCE]  (CAPTURE_RENDERER=software|mesa)" >&2
    exit 2
fi
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
output=$(realpath -m -- "$1")
ui_source=$(realpath -- "${2:-$root/ui/windows}")
fixture=$root/ui/windows/tests
runner=${QMLTESTRUNNER:-$(qmake6 -query QT_INSTALL_BINS)/qmltestrunner}
tmp=$(mktemp -d)
xpid=
cleanup() {
    if [[ -n $xpid ]]; then kill "$xpid" 2>/dev/null || :; wait "$xpid" || :; fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp/windows/tests" "$tmp/png" "$tmp/home" "$tmp/runtime"
chmod 700 "$tmp/runtime"
# Stage sources without touching the selected tree (also supports historical copies).
cp -a "$ui_source/." "$tmp/windows/"
cp "$fixture/LauncherMocks.qml" "$tmp/windows/tests/"
cp "$fixture/LauncherCapture.qml" "$tmp/windows/tests/tst_capture.qml"
cp -r "$fixture/covers" "$tmp/windows/tests/"
cd "$tmp/png"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS QT_SCREEN_SCALE_FACTORS QT_QUICK_BACKEND QSG_RHI_BACKEND
unset QSG_VISUALIZE QSG_RHI_PROFILE QSG_RENDER_LOOP
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/runtime" XDG_CONFIG_HOME="$tmp/home/config" XDG_CACHE_HOME="$tmp/home/cache" XDG_DATA_HOME="$tmp/home/data"
export LC_ALL=C.UTF-8 TZ=UTC QT_QUICK_CONTROLS_STYLE=Basic QT_SCALE_FACTOR=1 QT_FONT_DPI=96
case ${CAPTURE_RENDERER:-software} in
software)
    export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
    ;;
mesa)
    # Use a fresh password-protected virtual X server. -displayfd allocates a free
    # display, so this never attaches to the user's display (even when it is :0).
    export QT_QPA_PLATFORM=xcb QT_XCB_GL_INTEGRATION=xcb_glx QSG_RHI_BACKEND=opengl
    export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe QSG_RENDER_LOOP=basic QSG_INFO=1
    export __GLX_VENDOR_LIBRARY_NAME=mesa
    if [[ -r /usr/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
        export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
    fi
    export XAUTHORITY="$tmp/Xauthority"
    touch "$XAUTHORITY"
    cookie=$(mcookie)
    xauth -q add :0 . "$cookie"
    "${XVFB:-Xvfb}" -displayfd 3 -auth "$XAUTHORITY" -screen 0 1600x960x24 -dpi 96 -nolisten tcp -noreset \
        3>"$tmp/display" >"$tmp/xlog" 2>&1 &
    xpid=$!
    for ((i=0; i<100; i++)); do
        [[ -s "$tmp/display" ]] && break
        if ! kill -0 "$xpid" 2>/dev/null; then cat "$tmp/xlog" >&2; exit 1; fi
        sleep .05
    done
    read -r number <"$tmp/display" && [[ $number =~ ^[0-9]+$ ]] || { echo 'Virtual display failed to start.' >&2; exit 1; }
    export DISPLAY=:$number
    xauth -q add "$DISPLAY" . "$cookie"
    glxinfo -B >"$tmp/device"
    grep -i 'OpenGL renderer string:.*llvmpipe' "$tmp/device" || { echo 'llvmpipe is unavailable on the virtual display.' >&2; exit 1; }
    ;;
*) echo 'CAPTURE_RENDERER must be software or mesa.' >&2; exit 2;;
esac
"$runner" -import "$root/sdk/client/qml" -input "$tmp/windows/tests/tst_capture.qml" "LauncherCapture::test_capture" 2>&1 | tee "$tmp/render.log"
if [[ ${CAPTURE_RENDERER:-software} = mesa ]]; then
    grep -q 'Capture scene graph: OpenGL' "$tmp/render.log" || { echo 'Qt did not render the capture with OpenGL.' >&2; exit 1; }
fi
names=(pcs-empty pcs-populated library settings-video pcs-handheld)
# The older UI snapshots predate the address dialog and controller shelves.
for name in add-pc library-handheld settings-handheld settings-interface; do
    if [[ -s "$name.png" ]]; then names+=("$name"); fi
done
for name in "${names[@]}"; do [[ -s "$name.png" ]] || { echo "Missing capture: $name" >&2; exit 1; }; done
mkdir -p "$output"
cp -- "${names[@]/%/.png}" "$output/"
printf 'Wrote launcher captures to %s\n' "$output"
