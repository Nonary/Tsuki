# Bazzite client setup

This guide covers a native Tsuki client build on Bazzite. The repository does not provide a Bazzite RPM or a Flatpak manifest.

## Tested environment

The exercised configuration is x86-64 Bazzite 45 stable, KDE Kinoite with Plasma Wayland and the NVIDIA Open driver, on kernel `7.2.15-ogc1.1.fc45.x86_64`. Tsuki has been built and launched on this configuration, paired with Amaterasu, and used to display a 1080p60 H.264 stream. This does not qualify every Bazzite image, GPU, kernel, codec, audio profile or input device.

## Dependencies and build

Use the [Linux build runbook](linux-runbook.md) and the [SDK runtime prerequisites](https://github.com/Nonary/Streaming-SDK/blob/main/runtime/README.md#run-without-an-application-checkout). A native build needs Rust and Cargo, C/C++ compilers, CMake, pkg-config, Python 3, Qt 6 Quick/QML/Controls/SVG, SDL2 2.24 or newer, OpenGL/EGL, FFmpeg (`avcodec`, `avutil`, `swscale`), OpenSSL, Opus and FreeType. Wayland, ALSA and Vulkan development packages support their corresponding integrations. The worker sandbox needs Bubblewrap, libseccomp, working user namespaces and binutils.

```sh
git clone --recurse-submodules https://github.com/Nonary/Tsuki.git
cd Tsuki
cargo fetch --locked
cargo fetch --manifest-path sdk/runtime/Cargo.toml --locked
cargo build --workspace --locked --offline
target/debug/tsuki-launcher
```

Run from the checkout with `target/debug/tsuki-launcher`. This source-build route does not layer packages into the Bazzite deployment or install a system service. Optional Vulkan/PyroWave features have additional build dependencies; they are not required for the standard H.264 stream.

## Connect and use

Start the Amaterasu host through its [Linux service setup](https://github.com/Nonary/Amaterasu/blob/main/docs/web-console.md#persistent-linux-service), then add that host in Tsuki and complete pairing. Tsuki runs in the signed-in desktop session. The Amaterasu host owns capture drivers and server-side input permissions; Tsuki does not install or replace them.

Tsuki uses the desktop's PipeWire/PulseAudio service for audio playback. Check the output selected for the Tsuki stream in KDE Audio settings. Keyboard, pointer and controller input are read by the client and sent to the paired host; host permissions and client device access both need to be available. Do not add broad device overrides unless the specific device is inaccessible and the change is understood.

To stop, disconnect the stream in Tsuki, then exit the launcher. The app does not stop Amaterasu or alter its host services.

## Coexistence and rollback

Tsuki is a client and does not claim the GameStream host ports or manage the virtual display driver. It can sit alongside Moonlight as a separate client. Each active stream uses host capacity and the selected client's input and audio settings.

This source-build route installs no system files. To roll back, check out the previous Tsuki revision and rebuild it. To remove a development build, exit the launcher and remove its checkout or build directory. Tsuki's profile and pairing data are separate user data; removing the build does not reset them. The Amaterasu host, driver, pool and broker need their own rollback procedures.

## Known limitations

The tested Bazzite configuration above is the only one claimed here. H.264 video has been exercised at 1080p60, but this is not a claim for other codecs or higher refresh rates. Audio route behavior depends on the active PipeWire profile; A/V drift has not been qualified across Bazzite audio devices. Controller availability can also depend on another desktop application holding the device.
