# Controller launcher

This small `launcher-ui/1` scene uses Qt Quick and
[SDK launcher actions](../../../sdk/client/qt/README.md#launcher-actions).
It needs no native helper, companion plugin or shared file. Use the D-pad
and bottom face button, the arrow keys and Enter, or a mouse. In a trusted
prompt move from **Cancel** to **Allow**, then confirm.

Open a saved library, save a 1080p60 PC preset and override a game to
90 FPS. Select the same game again after restarting. **Use PC settings**
removes the override. Wake requires a previously learned MAC. The network
test uses the connectivity service selected by Tsuki. **Refresh controllers**
requests a fresh snapshot. The final four ID characters help distinguish
rows in the current list and change after saving. Sensor sharing is available
only on eligible visible devices with an approved provider.

The top face button and **F5** also refresh the controller list. While a
controller action is selected, connecting or removing a device requests
approval for a new snapshot. If the change happens during a save prompt,
that prompt stays unchanged and the stale edit is discarded. Re-select
the intended device after the refresh. Declining a refresh stops updates
until another read is approved. Leaving the controller section cancels
automatic refresh prompts.

## Package

From the Tsuki tree, set `pkg` to a disposable Linux package containing
`tsuki-launcher` and its matching `tsuki` companion. Keep isolation enabled.

```sh
mkdir -p "$pkg/core-plugins"
scene=examples/providers/controller-launcher
"$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary "$scene/scene.qrc" \
    -o "$pkg/core-plugins/core.launcher-ui.controller-demo.rcc"
cp "$scene/launcher-ui.json" "$pkg/core-plugins/"
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "$pkg/tsuki-launcher" --smoke-test
```

For a manual test, pair a computer using the built-in launcher first.
Open the package normally. Press **F10** to return to the built-in UI.
The smoke test uses a temporary profile, performs no real actions and
checks rendering with this contract. A live profile save affects playback
and other launchers sharing that profile.

## Linux regression tests

Set `tests` to the absolute path of `ui/windows/tests` and `backend` to a
built Tsuki companion. Configure an empty build directory with the same
qmdnsengine options as the Qt launcher. Run only with trusted test packages.
The comparison deliberately runs linked code in a separate disposable profile.

```sh
qmake6 "$tests/launcher_actions.pro" MDNS_PREFIX=/path/to/static/qmdnsengine
make
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --routes
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --lifecycle
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --hotplug
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --stream-backend "$backend"
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --private-wake
python3 "$tests/test_launcher_actions.py" ./test-launcher-actions --private-connectivity "$backend"
```

Add `--gamepad-ui /path/to/migrated/core-plugins` to the demo, hotplug,
stream, wake or connectivity run to repeat with a migrated Gamepad UI package.
The normal fixture uses a synthetic paired PC, two
same-family controller rows and a recording companion. It also interrupts
the worker during a pending confirmation. The separate `--routes` fixture
uses its own scene to check paired reads, protocol fields, saved library
choices, calibration, decoded covers and legacy preferences against a
simulated companion. The stream fixture checks a settings-only scene's
approved edits and editor handoff with the real plugin manager. It compiles one
independent host/session provider, checks the same binary in both modes,
and requires successful authorization and negotiation with the saved game
profile after restarting. It uses a headless synthetic session. The wake
and connectivity checks run in separate loopback-only network namespaces.
They verify the exact packet and the real offline command path respectively.
They do not turn on a physical PC or confirm public port reachability.

The separate `--lifecycle` scene checks discovery, cancelled pairing,
calibration stop, a saved library with correct and changed identities,
local disconnect, separate remote quit requests, and legacy preference
and wake calls. Its synthetic companion records commands without forwarding
them. Each phase uses a fresh profile inside a private loopback network.
To check the display rate signal too, add `CONFIG+=synthetic_display`
to qmake when building this test with the matching Qt GUI private headers.
Only the test process receives an offscreen 73 Hz display event.

The `--hotplug` fixture changes simulated same-family controller identities
while the trusted user prompt is open. It covers removal, an empty list,
reconnection, declined refresh, manual refresh by keyboard and controller,
and a successful edit after replacing all aliases. The independent SDK
`client/qt/tests/controller_policy.cpp` fixture checks actual SDL3 virtual
device attachment and removal before the visibility filter.

### Comparing isolated launcher costs on Linux

Build `gamepad_launcher.pro` separately in each worker revision with qmake6
and make. In a disposable copy of the earlier revision, use the current
`test_gamepad_launcher.cpp` as the measurement source and keep that
revision's own worker, SDK, resources and project file. Supply the same
compatible Gamepad UI package for both runs. The optional migrated package
measures an extra profile read before launching.

```sh
python3 "$tests/measure_gamepad_launcher.py" \
    "$baseline/test-gamepad-launcher" "$current/test-gamepad-launcher" \
    "$compatible/core-plugins" --migrated "$migrated/core-plugins" --runs 15
```

The script warms up each variant and rotates their order. It reports the
time from a controller gesture to the worker's library or launch request,
RGB32 frame count and bytes, process tree CPU time and largest process RSS.
The scene receives synthetic replies. The timings omit user approval,
remote responses and media playback.

## Migrating a scene

Keep menus and button policy in QML. Detect the versioned API at runtime.
Replace helper-based file writes with `saveStream` and `clearGame`, use
`loadStream` before deriving bitrate and mode, and refresh from the
completion signal. Request a fresh controller list on entry and on
`controllersChanged()`. Submit an entire ordered list of aliases with visibility and
sharing choices. Pass a saved endpoint to `wakePc`. Call
`backend.run("test-network", ep, [])` and handle `message` and `done`.
Remove native lookup, shared-memory rendezvous and direct device access
from the isolated path. Old helper state is never imported automatically.
