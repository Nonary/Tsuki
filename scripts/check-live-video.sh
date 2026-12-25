#!/usr/bin/env bash
# Opt-in GameStream integration across two disposable virtual X11 displays.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"
if [[ $# -gt 1 ]] || [[ $# == 1 && "$1" != --audio && "$1" != --resume-status && "$1" != --vaapi-recovery ]]; then
    echo 'Usage: scripts/check-live-video.sh [--audio | --resume-status | --vaapi-recovery]' >&2
    exit 2
fi

dependencies=(bwrap timeout ip Xvnc xdpyinfo xauth python3 vibeshine)
if [[ $# == 1 && "$1" == --audio ]]; then
    dependencies+=(dbus-daemon pipewire pipewire-pulse wireplumber pactl parec ffmpeg)
fi
for dependency in "${dependencies[@]}"; do
    if [[ ! -x "/usr/bin/$dependency" ]]; then
        printf 'Missing integration test dependency: /usr/bin/%s\n' "$dependency" >&2
        exit 2
    fi
done
if ! /usr/bin/python3 -I -c 'from Xlib import X' >/dev/null 2>&1; then
    echo 'Missing integration test dependency: Python 3 Xlib' >&2
    exit 2
fi

target="${CARGO_TARGET_DIR:-target}"
target=$(realpath -m -- "$target")
CARGO_TARGET_DIR="$target" cargo build --workspace --locked --offline

extra_mounts=()
if [[ $# == 1 && "$1" == --vaapi-recovery ]]; then
    render_node=/dev/dri/by-path/pci-0000:00:02.0-render
    if [[ ! -c "$render_node" ]]; then
        echo "Missing Intel render node: $render_node" >&2
        exit 2
    fi
    test_bin=$(CARGO_TARGET_DIR="$target" cargo test --manifest-path sdk/runtime/Cargo.toml --lib --locked --offline \
        --no-run --message-format=json | /usr/bin/python3 -I -c '
import json
import sys
for line in sys.stdin:
    item = json.loads(line)
    if item.get("reason") == "compiler-artifact" and item.get("executable"):
        print(item["executable"])
')
    [[ -x "$test_bin" ]]
    node=$(realpath -- "$render_node")
    render_name=${node##*/}
    pci_device=$(realpath -- "/sys/class/drm/$render_name/device")
    device_number=$(<"/sys/class/drm/$render_name/dev")
    if [[ "$node" != /dev/dri/renderD* || "$pci_device" != /sys/devices/pci*/0000:00:02.0 ]]; then
        echo "Unexpected Intel render-node or PCI metadata path" >&2
        exit 2
    fi
    extra_mounts=(--dev-bind "$node" "$node"
                  --ro-bind "$pci_device" "$pci_device"
                  --symlink "$pci_device/drm/$render_name" "/sys/class/drm/$render_name"
                  --symlink "$pci_device/drm/$render_name" "/sys/dev/char/$device_number"
                  --setenv MOONLIGHT_TEST_RENDER_NODE "$node"
                  --setenv LIBVA_DRIVER_NAME iHD
                  --ro-bind "$test_bin" /test/vaapi-tests)
fi

# Only the installed toolchain, three read-only system data paths, the test
# driver and the client are visible. /work, /tmp, /run are private. The real home directory is absent.
exec /usr/bin/timeout --kill-after=5s 90s /usr/bin/bwrap \
    --die-with-parent --new-session --unshare-net --unshare-pid --unshare-ipc \
    --clearenv --setenv PATH /usr/bin --setenv LANG C.UTF-8 \
    --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib \
    --symlink usr/lib /lib64 --dev /dev --proc /proc --tmpfs /tmp \
    --tmpfs /work --dir /run --dir /etc \
    --ro-bind /etc/passwd /etc/passwd --ro-bind /etc/group /etc/group \
    --ro-bind /etc/fonts /etc/fonts \
    --ro-bind "$target/debug/moonlight-7" /test/client \
    --ro-bind "$repo/scripts/check-live-video.py" /test/check-live-video.py \
    "${extra_mounts[@]}" --chdir /work -- /usr/bin/python3 -I -u /test/check-live-video.py "$@"
