# Linux validation

For DualSense, see [session gamepad input](windows-media.md#gamepad-input-on-linux-and-windows).
Install the ALSA development package for wired waveform haptics and controller
speaker output, and connect the controller before starting the stream.
`target/debug/moonlight-7 input-status` identifies the selected controller.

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

## Local build and offline checks

Build with Cargo and rustc 1.100.1, Git, tar, patch, CMake, a C compiler, pkg-config and development files for OpenSSL, FFmpeg (libavcodec and libavutil), SDL2, FreeType 2 and libopus. The build reads three local Git objects recorded in [Decision 0002](decisions/0002-linux-video-slice.md). By default it reads them from the adjacent `moonlight-qt/moonlight-common-c/moonlight-common-c` checkout and its `enet` and `nanors` directories. Set `MOONLIGHT_COMMON_CHECKOUT` to the absolute path of an equivalent local checkout if needed. The script exports objects into Cargo's build directory and leaves reference checkouts untouched. Cargo.lock pins the Rust dependencies. Offline build requires those versions already cached.

```sh
cd Tsuki
cargo fmt --all -- --check
cargo build --workspace --locked --offline
cargo check --workspace --all-targets --locked --offline
cargo test --workspace --locked --offline
cargo clippy --workspace --all-targets --locked --offline -- -D warnings
cargo run --locked --offline -- --help
cargo run --locked --offline -- fixture
```

The fixture must exit zero with `offline fixture: memory sink accepted 3, hook skipped 1`. The sink checks three different expected rows in order. It uses no sockets, actual encoded packets, compositor or display. The compile-fail doctest exercises the single-use continuation. The nested-hook test checks order and the original error.

The decoder/window fixture uses FFmpeg with libx264, ffprobe, Python 3, and disposable files:

```sh
fixture_dir=$(mktemp -d)
scripts/make-video-fixture.sh "$fixture_dir/units.bin"
SDL_VIDEODRIVER=dummy target/debug/moonlight-7 video-fixture "$fixture_dir/units.bin"
rm -rf "$fixture_dir"
```

Expect 60 H.264 access units, 60 decoded frames, 60 SDL presents, at least two luma transitions, and a released window/decoder. Run the same command with the `SDL_VIDEODRIVER` assignment removed on a responsive authorized Linux desktop to view the moving pattern. The dummy driver exercises software presentation without a physical window.

## Compare PyroWave decoding on Steam Deck

Set `MOONLIGHT_QT` to the absolute path of a Moonlight Qt checkout with its
PyroWave sources. From the Tsuki root, build the reference and candidate
with the same Qt, Vulkan and SDL2 toolchains. Install GNU patch, glslc and
glslangValidator before running these commands.

```sh
for build in reference candidate; do
    shaders=0
    if [ "$build" = candidate ]; then shaders=1; fi
    mkdir -p "$build"
    (
        cd "$build" &&
        qmake6 ../client/native/pyro/linux.pro MOONLIGHT_QT="$MOONLIGHT_QT" PYRO_DECK_SHADERS="$shaders" &&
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
Repeat in reverse order to check for thermal or clock drift. The hold flag
requests the viewer's scoped performance setting without pacing submissions.
For a fixed workload at 116 FPS, add `SOOKI_BENCH_116=1`. Compare the
`sum GPU us` span from first decode work to draw completion. To check clocks,
repeat with `SOOKI_DECK_GPU_HOLD=0` and log the amdgpu `freq1_input` sensor
both before and during each run. Check the process's DRM compute and graphics
times separately because the two queues can overlap. The system-wide busy
counter includes other clients.
