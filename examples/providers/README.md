# Replace a provider and keep its settings

These examples use the same backend and store. The native filter changes luma, the Python program edits any settings page, and the Qt scene delegates form rendering to the host. Neither frontend knows the filter's keys. The example scene is a settings browser only. It has no pairing or streaming controls.


The standalone editor is running without a launcher scene. The test companion reads the filter declaration and the installed Shadow Lift manifest from a disposable package. Editing the form requires no video device.

## Try the native provider on Linux

Start at the repository root with a [working native build](../../docs/linux-runbook.md). Use a private, disposable package to avoid changing your preferences. The commands that load the native library turn off isolation for that invocation only. Use native mode only with trusted code.

```sh
cargo build --workspace --locked --offline
pkg=$(mktemp -d)
cp target/debug/tsuki "$pkg/"
touch "$pkg/portable.dat"
mkdir "$pkg/core-plugins"
cc -std=c11 -shared -fPIC -O2 -Isdk/client/include sdk/client/examples/levels.c \
    -o "$pkg/core-plugins/core.video-filter.levels.so"
cp sdk/client/examples/video-filter.json "$pkg/core-plugins/"
STREAMING_CORE_SANDBOX=off "$pkg/tsuki" plugins check-media
python3 sdk/client/examples/providers/settings.py "$pkg/tsuki"
python3 sdk/client/examples/providers/settings.py "$pkg/tsuki" core.video-filter.levels \
    --set direction=Darker --set strength=9
STREAMING_CORE_SANDBOX=off SDL_VIDEODRIVER=dummy "$pkg/tsuki" video-fixture sdk/runtime/assets/sweep-720p.h264au
```

Set `--set enabled=false` and run the fixture again. The canonical decoder hash stays the same. The renderer input should now match that hash. Use `--reset` to remove this provider's overrides. Each change takes effect on the next open.

The [binding](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/video-filter.json) declares three controls. The [C implementation](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/levels.c) reads their effective values in `open` using [provider_settings.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_settings.h). To make a new filter, change the ID consistently in the binding, table and filename. Keep `video-filter/1` as the contract. Rename the binding to `video-filter.<name>.json` to install it beside other filters. The user picks one unless the filters [opt into stacking](../../docs/core-plugins.md#stack-an-operation) or declare compatible [support](../../docs/core-plugins.md#support-another-plugin). See [provider lifetimes and ABI](../../docs/core-plugins.md).

## Draw on the picture

The [draw examples](https://github.com/Nonary/Streaming-SDK/tree/main/client/examples/draw/) add zoom, split screen, a menu, a local pointer, two effects and a test image. Check their pixels with `sh sdk/modules/client/tests/draw-gl.sh` for Linux OpenGL or `scripts/test-draw-plugins.sh` for Windows D3D11.

On Linux, add the portable zoom provider to the same private package. Use a display with OpenGL 3.3 or newer.

```sh
cc -std=c11 -shared -fPIC -O2 -Isdk/client/include sdk/client/examples/draw/zoom.c \
    -o "$pkg/core-plugins/core.video-draw.zoom.so"
cp sdk/client/examples/draw/video-draw.zoom.json "$pkg/core-plugins/"
STREAMING_CORE_SANDBOX=off "$pkg/tsuki" plugins check-media
STREAMING_CORE_SANDBOX=off "$pkg/tsuki" video-fixture sdk/runtime/assets/sweep-720p.h264au
```

Warm colours and Vignette both opt into stacking. Vignette declares an optional dependency on Warm colours so it can apply its effect after Warm colours. The [guide](../../docs/draw-plugins.md) explains the contract.

## Work with another plugin

The [pacing example](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/pacing/cushion.c) shows each picture a little later than `core.vrr` would. Its [binding](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/pacing/video-pacing.cushion.json) requires the VRR provider. The package must opt both providers into [stacking](../../docs/core-plugins.md#stack-an-operation). Stock VRR stays exclusive. Run `scripts/test-pacing-adapter.sh` to test the pair.

## Add paired host preferences

Copy the [binding](../../sdk/client/examples/providers/client-protocol.json) and [declarations](../../sdk/client/examples/providers/core.client-protocol.example.json) into the same disposable package. The [client protocol guide](../../docs/client-protocol.md) explains each setting and the paired operations it affects.

```sh
cp sdk/client/examples/providers/{client-protocol,core.client-protocol.example}.json "$pkg/core-plugins/"
python3 sdk/client/examples/providers/settings.py "$pkg/tsuki" core.client-protocol.example
python3 scripts/test-client-protocol.py --backend "$pkg/tsuki"
```

The last command exercises the example against a temporary local peer using a separate copy of the backend.

## Try the shared UI elements

The [element gallery](../../docs/ui-elements.md) runs directly from QML or in the launcher slot. Try the same settings form with two different styles. The standalone settings browser below demonstrates a scene that only depends on Qt.

## Swap the UI

Try the [controller launcher](controller-launcher/) to exercise persistent stream settings, game overrides, Wake-on-LAN, network checks and controller management with isolation enabled.

For the settings editor example below, copy a [built Qt host](../../ui/windows/README.md) into the package. On Linux the two executables share a directory. Adjust the source path in the first line. Use a disposable Qt profile for linked tests.

```sh
cp /path/to/built/tsuki-launcher "$pkg/"
XDG_CONFIG_HOME="$pkg/config" "$pkg/tsuki-launcher" --plugin-settings core.video-filter.levels
"$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary examples/providers/launcher/scene.qrc \
    -o "$pkg/core-plugins/core.launcher-ui.settings.rcc"
cp examples/providers/launcher/launcher-ui.json "$pkg/core-plugins/"
XDG_CONFIG_HOME="$pkg/config" "$pkg/tsuki-launcher"
```

The first invocation opens the embedded editor before a launcher scene exists. With isolation enabled, an external scene can preview public core settings. Use **Ctrl+Shift+P** to open the trusted editor or let the scene request it with `backend.plugins.showSettings()`. Tsuki confirms a scene request in its own window. To request one page, pass a visible core plugin ID.

The [example scene](launcher/Main.qml) imports only Qt modules. Select **Use compact rows**, approve the change in Tsuki and restart to confirm it persisted. **Use standard rows** removes that override. To try an installed plugin, run `"$pkg/tsuki" plugins manage install streaming:collection tsuki.shadow-lift`. Use **All settings** to open the trusted editor. You can edit Shadow Lift while it is disabled.

To draw your own controls, request `backend.plugins.run("state", [])` and watch `changed` until the relevant page appears in `settingsPages`. Only the active packaged launcher's own page has an edit revision in isolation. Send this revision and the full override map with `run("save-settings", [page.id, page.revision, JSON.stringify(overrides)])`. Serialize requests while the bridge is busy. Treat labels as plain text. On rejection or timeout, recheck the page before offering another edit. Repository management and direct edits to other pages require a trusted frontend.

A different toolkit can implement the [same protocol](../../docs/plugin-protocol.md#portable-plugin-settings) directly. [settings.py](../../sdk/client/examples/providers/settings.py) uses only the Python standard library. A frontend that starts streams directly must also opt into installed repository operations with `--managed-plugins`. The Qt host already does this for launcher streams.

## Exercise the boundaries

```sh
python3 scripts/test-media-providers.py target/debug/tsuki
scripts/test-launcher-provider.sh /path/to/built/tsuki-launcher target/debug/tsuki
scripts/test-pacing-adapter.sh
```

The media test compiles real shared libraries in a private package, compares frame hashes and tests malformed bindings, ABI failures, devices, worker audio and partial cleanup. The launcher test starts the SDK worker without a native scene and rejects invalid layout data. In a disposable profile with isolation disabled it checks the example scene and edits a managed setting. It then restores the stock launcher and checks the saved value. The pacing replay tests a configurable native provider without a monitor.

On Windows, run from the release workspace with MSYS2 UCRT64 GCC and Python 3 on the path. Supply the directory containing the matching runtime DLLs if they are separate from the new backend.

```bat
python3 scripts\test-media-providers.py backend-target\release\tsuki.exe --runtime "%USERPROFILE%\Network Share\Tsuki"
```

The Windows test uses a dummy SDL window with a package renderer to avoid opening a real DXGI display. Both platforms exercise the multichannel worker. Linux also exercises the Unix stereo worker. The desktop mapping fixture runs under `cargo test --manifest-path sdk/runtime/Cargo.toml --locked --offline` on Linux and Windows GNU.

For the host editor alone, use a separate Qt build directory.

```sh
root=$PWD
build=$(mktemp -d)
mkdir "$build/frames"
(cd "$build" && qmake6 "$root/ui/windows/tests/plugin_settings.pro" && make -j4 && \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=Basic \
    STREAMING_TEST_SETTINGS_FRAMES="$build/frames" STREAMING_TEST_PLUGIN_BACKEND="$root/target/debug/tsuki" \
    ./plugin-settings-test)
```

The test saves a screenshot as `frames/default.png` and captures the compact editor before and after saving. It also verifies that a second frontend's change survives a stale save and that an invalidated setting can be left untouched or explicitly repaired.
