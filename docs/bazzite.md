# Bazzite client setup

This guide covers a native Tsuki client build on Bazzite. The repository does not provide a Bazzite RPM or a Flatpak manifest.

## Tested environment

The exercised configuration is x86-64 Bazzite 45 stable, KDE Kinoite with Plasma Wayland and the NVIDIA Open driver, on kernel `7.2.15-ogc1.1.fc45.x86_64`. Tsuki has been built and launched on this configuration, paired with Amaterasu, and used to display a 1080p60 H.264 stream. This does not qualify every Bazzite image, GPU, kernel, codec, audio profile or input device.

## Dependencies, build and install

Use the [Linux build runbook](linux-runbook.md) and the [SDK runtime prerequisites](https://github.com/Nonary/Streaming-SDK/blob/main/runtime/README.md#run-without-an-application-checkout). The Rust backend needs Rust/Cargo, C and C++ compilers, CMake, pkg-config, Python 3, SDL2 2.24 or newer, OpenGL/EGL, FFmpeg (`avcodec`, `avutil`, `swscale`), OpenSSL, Opus and FreeType. The Qt launcher also needs Qt 6 Quick/QML/Controls/SVG, SDL3 and qmdnsengine built as a static library. Wayland, ALSA and Vulkan development packages support their corresponding integrations. At runtime, the worker sandbox needs Bubblewrap, libseccomp, working user namespaces and binutils.

```sh
git clone --recurse-submodules https://github.com/Nonary/Tsuki.git
cd Tsuki
cargo fetch --locked
cargo fetch --manifest-path sdk/runtime/Cargo.toml --locked
cargo build --workspace --locked --offline

git clone https://github.com/cgutman/qmdnsengine.git build/qmdnsengine/src
git -C build/qmdnsengine/src checkout --detach 920c097ffa742e2968290f15d4dde6693aec02e5
cmake -S build/qmdnsengine/src -B build/qmdnsengine/build \
  -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX="$PWD/build/qmdnsengine/install"
cmake --build build/qmdnsengine/build --parallel
cmake --install build/qmdnsengine/build

repo=$PWD
mkdir -p build/bazzite/launcher
(cd build/bazzite/launcher && \
  qmake6 "$repo/ui/windows/ui.pro" MDNS_PREFIX="$repo/build/qmdnsengine/install" && \
  make -j2)
cp target/debug/tsuki build/bazzite/tsuki
cp build/bazzite/launcher/tsuki-launcher build/bazzite/tsuki-launcher
cp -a build/bazzite/launcher/core-plugins build/bazzite/core-plugins
packaging/linux/stage-fedora-qt.sh build/bazzite
python3 packaging/linux/install-user.py install build/bazzite
```

Run the build commands in a Fedora 45 environment with those development dependencies. The two executable files and the launcher's `core-plugins/` directory must be together in the install input. `stage-fedora-qt.sh` copies the Qt 6 libraries, Wayland and SVG plugins, QML imports, Controls Basic style and installed Qt license files into the stage, then writes `qt.conf` for that private runtime. The installer copies these files beside the executables and uses them when launching the GUI.

The installer places files in `~/.local/opt/tsuki`, adds `tsuki` and `tsuki-launcher` commands in `~/.local/bin`, and creates a desktop entry. The launcher sets `__NV_DISABLE_EXPLICIT_SYNC=1` by default for the tested NVIDIA setup and respects an existing value. This is a per-process user setting. The installer does not add an RPM, Flatpak, system service, driver, firewall rule or kernel module. Optional Vulkan/PyroWave features have additional build dependencies; they are not required for the standard H.264 stream.

## Connect and use

Start the Amaterasu host through its [Linux service setup](https://github.com/Nonary/Amaterasu/blob/main/docs/web-console.md#persistent-linux-service), then add that host in Tsuki and complete pairing. Tsuki runs in the signed-in desktop session. The Amaterasu host owns capture drivers and server-side input permissions; Tsuki does not install or replace them.

Tsuki uses the desktop's PipeWire/PulseAudio service for audio playback. Check the output selected for the Tsuki stream in KDE Audio settings. Keyboard, pointer and controller input are read by the client and sent to the paired host; host permissions and client device access both need to be available. Do not add broad device overrides unless the specific device is inaccessible and the change is understood.

To stop, disconnect the stream in Tsuki, then exit the launcher. The app does not stop Amaterasu or alter its host services.

## Coexistence and rollback

Tsuki is a client and does not claim the GameStream host ports or manage the virtual display driver. It can sit alongside Moonlight as a separate client. Each active stream uses host capacity and the selected client's input and audio settings.

To remove this user install, exit Tsuki and run `~/.local/opt/tsuki/install-user.py uninstall`. The installer removes only its managed binaries, commands and desktop entry; settings and pairing data stay in the user's existing XDG directories. To update an install, run its uninstaller and install the newly built binaries. The Amaterasu host, driver, pool and broker are separate and are not changed by these client commands.

## Known limitations

The tested Bazzite configuration above is the only one claimed here. H.264 video has been exercised at 1080p60, but this is not a claim for other codecs or higher refresh rates. Audio route behavior depends on the active PipeWire profile; A/V drift has not been qualified across Bazzite audio devices. Controller availability can also depend on another desktop application holding the device.
