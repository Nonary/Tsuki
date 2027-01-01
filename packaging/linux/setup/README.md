# Tsuki Linux setup

Setup uses the shared evergreen installer in Streaming-SDK/modules/updates/linux. Building it also needs the .NET 10 SDK, clang, Rust, static libc and the pinned runtime tree prepared with the SDK setup README. Use its compact library recipe to prepare `$compact_libs`. Use `--check-updates` to check GitHub without installing or `--bundled` for offline setup. Select Stable or Pre-Release with `--channel`. Beta bundles require Pre-Release.

For release packaging, add `--release` only with a qualified stage. The default marks the file as a local preview. The version and prerelease suffix come from client/Cargo.toml. Publish the verified `TsukiSetup.run` in an immutable Nonary/Tsuki release. Increase the numeric version for each release. See the SDK setup README for the complete asset requirements.

Build the release backend with Cargo and the Qt 6 launcher with qmake6 using the Linux directions in ui/windows/README.md. Stage the `tsuki` and `tsuki-launcher` executables together with the launcher's core-plugins directory. For each of `sdk/modules/client/core-vrr` and `sdk/modules/client/core-repair`, configure a separate CMake build with BUILD_TESTING=OFF, CMAKE_BUILD_TYPE=Release and CMAKE_INSTALL_PREFIX set to that stage. Build and install both to supply shared libraries, bindings and the FidelityFX notice. Use the matching static qmdnsengine license.

Use the [frozen bootstrap inputs](../../../bootstrap/README.md). From the Tsuki root, run

```sh
python3 -B packaging/linux/setup/build.py "$stage" TsukiSetup.run \
  --mdns-license "$mdns/LICENSE.txt" --sdk "$tooling" --runtime-usr "$runtime_usr" --compact-libs "$compact_libs" \
  --bootstrap "$bin" --signing-key "$credential" --sequence "$sequence" --feed "$feed"
./TsukiSetup.run --check
```

The runtime includes Qt 6 Quick, Controls, SVG, SDL2 compatibility, SDL3, OpenSSL and FFmpeg. Linux must allow Bubblewrap user namespaces. On machines without a graphics device the launcher uses Qt Quick software rendering. The smoke check exercises the offline fixture and isolated Qt launcher with temporary settings. Existing Flatpak profiles are separate.

The renderer reads the Windows Window.xaml Landscape and LakeMotion from the bundle. It translates the WPF drawing primitives into vector layers, applies the storyboard and uses the same 2.4-second sine interpolation between boat destinations. Review the renderer whenever the WPF scene gains a new shape, brush or timeline.
