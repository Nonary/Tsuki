# Linux validation

For DualSense, see [session gamepad input](windows-media.md#gamepad-input-on-linux-and-windows).
Install the ALSA development package for wired waveform haptics and controller
speaker output, and connect the controller before starting the stream.
`target/debug/tsuki input-status` identifies the selected controller.

### DualSense left-stick guard and Multiuser on Steam Deck

Open **Settings → Plugins → Install or manage plugins** in the isolated launcher.
In the full-screen browser, use the bumpers to change sections, the D-pad to
select a plugin, and Confirm to configure it. The menu offers **Compact view**.

- **Installed → DualSense Stick Guard**: **Filter left-stick reversals** is
  enabled by default for the paired Bluetooth DualSense only. The default
  jump threshold is 34 stick units/ms. Raise it if very fast intentional turns
  are suppressed. Changes apply on the next stream. The private Deck package
  uses `dualsense-guard.sha256` beside the native backend; without a matching pin,
  reports pass through unchanged. The legacy `TSUKI_DUALSENSE_LX_GUARD=0`
  override turns it off. Older SDL workers and replacement mappers do not filter.
- **Installed → Multiseat (Multiuser)**: enable Multiseat and reopen the paired
  library. Session actions depend on the host advertising compatible Multiuser
  support. Managed sessions use the console pairing, not the legacy port.

### DualSense adaptive triggers on Steam Deck

If buttons work but adaptive triggers fail, check the client sandbox. With
only Flatpak's `input` and `dri` devices, SDL can identify a Bluetooth DualSense
through evdev while rejecting effect reports. Check whether the controller's
`/dev/hidrawN` node is visible inside Tsuki with
`flatpak run --command=sh io.github.Nonary.Sooki -c 'ls /dev/hidraw*'`.

Flatpak 1.18.4 has no hidraw-only device permission. If you accept exposing
all devices accessible to your user account to Tsuki, run
`flatpak override --user --device=all io.github.Nonary.Sooki`. Fully quit
and reopen Tsuki before reconnecting. The override persists across updates.
To revoke the extra access while keeping input and graphics, run
`flatpak override --user --nodevice=all --device=input --device=dri io.github.Nonary.Sooki`
and restart Tsuki.

### DualSense touch after reconnecting

If buttons return after a reconnect but touch or click is missing, check access to the same controller’s touch device. The [Linux input adapter](../sdk/runtime/src/input/sdl/linux_touch.rs) can read the separate evdev touch surface. SteamOS may inhibit that surface while Steam owns the device. The optional [touch helper](../scripts/steamdeck/) reads the corresponding hidraw reports and supplies touch data over a user socket.

For the packaged Flatpak, the user socket unit targets the app’s data directory. For other installations, check that the socket path matches the viewer’s `XDG_DATA_HOME`. The helper uses the session user’s existing device access. Verify touch, click, release and reconnect independently during a stream. The Deck’s built-in controller can also move SDL polling onto a worker to keep synchronous USB updates off the event thread.

## Local build and offline checks

Install the [SDK runtime prerequisites](../sdk/runtime/README.md#run-without-an-application-checkout). The SDK includes pinned transport and Linux PyroWave sources. Set `STREAMING_PYRO_LIB_DIR=''` to build only standard codecs. Offline Cargo builds require cached dependencies. On a new machine, fetch the dependencies for both the application and the SDK runtime before going offline. Cargo builds the embedded worker separately from the runtime lockfile.

Default [SDK isolation](decisions/0008-plugin-sandbox.md) needs Python 3, Bubblewrap, libseccomp and working user namespaces. External media workers also use `/usr/bin/readelf` from binutils and `/sbin/ldconfig` to locate system libraries. Install SDL 2.24 or newer and Mesa EGL with the software rasterizer for drawing. Check that the runtime can start workers inside any outer container.

```sh
cd Tsuki
cargo fmt --package tsuki -- --check
cargo build --workspace --locked --offline
cargo check --workspace --all-targets --locked --offline
cargo test --workspace --locked --offline
cargo test --manifest-path sdk/runtime/Cargo.toml --workspace --locked --offline
cargo test --manifest-path sdk/plugins/Cargo.toml --workspace --locked --offline
cargo test --manifest-path sdk/client/Cargo.toml --locked --offline
cargo clippy --workspace --all-targets --locked --offline -- -D warnings
cargo run --locked --offline -- --help
cargo run --locked --offline -- fixture
```

The fixture must exit zero with `offline fixture: memory sink accepted 3, hook skipped 1`. The sink checks three different expected rows in order. It uses no sockets, actual encoded packets, compositor or display. The compile-fail doctest exercises the single-use continuation. The nested-hook test checks order and the original error.

The decoder/window fixture uses FFmpeg with libx264, ffprobe, Python 3, and disposable files:

```sh
fixture_dir=$(mktemp -d)
scripts/make-video-fixture.sh "$fixture_dir/units.bin"
SDL_VIDEODRIVER=dummy target/debug/tsuki video-fixture "$fixture_dir/units.bin"
rm -rf "$fixture_dir"
```

Expect 60 H.264 access units, 60 decoded frames, 60 SDL presents, at least two luma transitions, and a released window/decoder. Run the same command with the `SDL_VIDEODRIVER` assignment removed on a responsive authorized Linux desktop to view the moving pattern. The dummy driver exercises software presentation without a physical window.

For a real paired loopback stream, run `bash scripts/check-live-video.sh`.
It passes Tsuki's backend and storage identity to the [SDK harness](../sdk/runtime/tests/check-live-video.sh).
The harness uses a temporary profile and private virtual displays. See
[SDK validation](../sdk/runtime/README.md#verify-on-linux) for optional audio,
resume and VA-API recovery checks.

## Check Wayland presentation feedback

On a responsive Wayland desktop with SDL2 and Wayland development support, collect a combined client and compositor protocol trace for the synthetic clip. Use a disposable directory and keep the trace local.

```sh
fixture_dir=$(mktemp -d)
scripts/make-video-fixture.sh "$fixture_dir/units.bin"
WAYLAND_DEBUG=client SDL_VIDEODRIVER=wayland target/debug/tsuki \
    video-fixture "$fixture_dir/units.bin" --wayland-feedback --absolute-pacing \
    >"$fixture_dir/wayland.log" 2>&1
python3 scripts/check-wayland-feedback-trace.py "$fixture_dir/wayland.log" --report-cadence
scripts/check-wayland-feedback-lifecycle.sh
```

The fixture uses absolute deadlines at the configured frame rate, 60 FPS by default. `--absolute-pacing` also counts deadlines already past when the wait began. Keep timestamp coverage alongside cadence percentiles. A late deadline alone cannot establish whether a frame reached the display. The optional `--require-resize`, `--require-visibility`, `--require-pending-hide` and `--require-replacement` checks require traces from tests that actually exercised those surface changes.

## Compare PyroWave decoding on Steam Deck

Use the [bundled SDK sources](../sdk/runtime/vendor/README.md). From the
Tsuki root, build the reference and candidate
with the same Qt, Vulkan and SDL2 toolchains. Install GNU patch, glslc and
glslangValidator before running these commands.

```sh
for build in reference candidate; do
    shaders=0
    if [ "$build" = candidate ]; then shaders=1; fi
    mkdir -p "$build"
    (
        cd "$build" &&
        qmake6 ../sdk/modules/client/pyro/linux.pro PYRO_DECK_SHADERS="$shaders" &&
        make test_present
    ) || exit 1
done
```

The default enables the candidate
when GNU patch and glslc are available. They compile build-local copies of
the coefficient and inverse wavelet shaders for the Deck RADV storage-buffer
path (1002:1435). Other devices keep the embedded programs.

The inverse transform keeps the default FP32 math and FP16 shared storage.
It loads the 20×20 coefficient tile, including its mirrored edges, in two
batches and writes the output in groups of 16×4 lanes. The codec's alternate
precision modes and devices without `shaderFloat16` retain their embedded
inverse transform. Use the same precision setting for both builds.

Run both binaries on the same Deck with playback closed. Use 3840×2160
10-bit 4:4:4 PyroWave input. Supply a single raw access unit as `detail.pw`
and two units as `motion.bin`, each prefixed by its four-byte big-endian
length. Run from the directory containing the inputs and both build directories.

```sh
set -e
export SOOKI_PYRO_ASYNC_COMPUTE=1 SOOKI_BENCH_DECK_HOLD=1
for build in reference candidate; do
    SOOKI_BENCH_DUMP="$build/detail.raw" "$build/test_present" detail.pw 360
    for n in 359 360; do
        SOOKI_BENCH_MOTION=1 SOOKI_BENCH_DUMP="$build/motion-$n.raw" \
            "$build/test_present" motion.bin "$n"
    done
done
for frame in detail motion-359 motion-360; do
    cmp "reference/$frame.raw" "candidate/$frame.raw" || exit 1
done
```

The dump replaces the CPU reference stage after timing. Each file contains
the final RGB10 target followed by three full-resolution R16 planes, totaling
82,944,000 bytes. Odd and even runs cover the two alternating pictures.
Repeat in reverse order to check for thermal or clock drift. The hold flag requests the viewer’s scoped performance setting for this benchmark. To compare without it, repeat with `SOOKI_DECK_GPU_HOLD=0`.
For a fixed workload at 116 FPS, add `SOOKI_BENCH_116=1`. Compare the
`sum GPU us` span from first decode work to draw completion. To check clocks,
log the amdgpu `freq1_input` sensor
both before and during each run. Check the process's DRM compute and graphics
times separately because the two queues can overlap. The system-wide busy
counter includes other clients.
