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
