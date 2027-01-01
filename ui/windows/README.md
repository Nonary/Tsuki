# Tsuki launcher

Tsuki uses a single minimal dark interface with [Inter](assets/Inter-OFL.txt) and the Midnight Indigo 月 icon. [View desktop and handheld screenshots](../../docs/ui-captures/README.md).

The source artwork is [tsuki-ink.png](assets/tsuki-ink.png). From the repository root, run `python3 scripts/build-tsuki-icons.py` with ImageMagick 7 to generate the launcher, desktop and installer icons. Use `--check` to verify the generated assets.

* **PCs** shows the selected host’s status and next action. Press **F5** or **Y** on a default Xbox layout to look for hosts. **Add PC** checks an address and optional port. Use **Options** for other host actions.
* **Library** shows the selected title, host, stream settings and **Play** or **Resume**. Press **Ctrl+F** to filter a multi-game library by words in the title. Press **Esc** to clear the filter and return to the previous selection. **Menu** or **X** opens details.
* **Settings** has a searchable desktop layout and a larger controller layout. With a controller attached, use a controller or touch to open the larger form. **Ctrl+F** searches desktop settings. The footer follows the controller family and face button mapping.

Tsuki uses the [SDK Qt adapter](../../sdk/client/qt/README.md) with its Rust backend. Keep the SDK submodule at the revision pinned by this checkout. The Linux launcher also uses `sdk/plugins/native/plugin_guest.h`. On Linux, the launcher opens `tsuki` in its own directory. On Windows, `UI\Tsuki.exe` opens `tsuki-ui-backend.exe` in the package root. Switching hosts clears the library. Only an authenticated response supplies app IDs. Qt preferences never store pairing PINs or keys.

## Tsuki as a Service

Amaterasu can start Tsuki full screen on the host. Use a build with the GameStream and Multiseat providers. In the host’s copy of Tsuki, check **Settings → Plugins → Core → Multiseat**. Enable managed desktops in Amaterasu and enter the full launcher path under **Settings → Host & diagnostics → Tsuki as a Service**.

Choose **Tsuki** from the app list on a paired client. Amaterasu gives the full-screen launcher temporary access to that client's library and managed seat. It requires no local pairing. **Play** starts the selected game on the isolated desktop. In **More options**, Multiseat shows **Launch in isolated session** or **Resume isolated session**. It hides the console choice and the saved desktop preference while hosted. Standalone Tsuki keeps its usual choices. Exit the viewer to return to the library on the original stream.

With compatible SDR settings, the Linux SDL and Windows DXGI renderers can process shared frames for the original stream's encoder. The viewer log shows `local video: SDK v1 composited first picture` on this path. Unsupported configurations use local encoded video. The [network statistics](../../docs/presentation-timing.md) show the remote client while fresh reports are available.

## Plugin and stream settings

On Linux and Windows, **Settings → Diagnostics → Sandbox core plugins** is on by default. Stock core plugins share one [SDK User worker](../../docs/decisions/0008-plugin-sandbox.md). Clear the checkbox and restart to run trusted core providers natively with full client access. Restart again after re-enabling it. This setting leaves unsigned local filters isolated.

Enable **Settings → Diagnostics → Test mode** to add an already-paired **Demo PC**
to the PCs page. **Demo PC → Test Stream → Play** opens the real viewer for ten
seconds of local 3840×2160, 60 fps H.264 SDR color bars with a moving white
marker. Windows uses the live decoder and DXGI presenter with the launcher's
current decoder, presentation and VRR preferences. Escape exits early; Play
starts over. No host, pairing, audio, or network stream is involved.

You can set resolution, frame rate, bitrate, decoder, and other stream preferences
before choosing a PC. With no real PC selected (including Demo PC), Settings edits
local stream defaults. A PC uses these until it has its own saved profile; existing
per-PC profiles take precedence. The demo codec, resolution and frame rate are fixed by its encoded pattern.
Calibration still needs a real paired PC, and codec and V-Sync prerequisites still apply.

**Settings → About → Core module updates** manages signed components separately
from application releases. GitHub builds default to **Stable**. **Pre-Release**
checks main daily. Maintainers manually promote tested builds to **Stable**. Until the first promotion, Tsuki uses the
bundled modules. Each channel keeps its own selections and rollback history.
Switching channels takes effect the next time each module starts. Restart
Tsuki to pick up changes to enabled components. See [launcher module updates](#launcher-module-updates) for how the current scene is selected. The current stream continues.

Check all configured modules or choose one to inspect its version, update it
or roll it back. The launcher shows failed checks independently. If an operator
sets `STREAMING_MODULES` to [custom sources](../../sdk/modules/README.md), the
launcher uses those pins and hides the GitHub channel selector.

New profiles start with **Install updates** on Stable. The first check is due at
startup, then every four hours. **Notify only** checks without installing; **Off**
leaves manual checks available. Existing choices persist. Custom sources start off.
The launcher checks the SDK schedule at startup and every minute while enabled.
It does not need a separate service running after exit.

**Settings → Plugins** manages the installed library, available plugins and their
repositories. The bundled collection can be browsed and installed offline. Install a
plugin, then enable it when you want to use it in a stream. Configuration and enablement
are saved by the companion backend, not in the launcher’s session. No module folders or
key files are needed. See [installing a release](../../docs/plugins.md#install-a-release), [Multiseat](../../docs/plugins.md#multiseat) and [storage and trust](../../docs/plugins.md#storage-and-portability).

In the sandboxed launcher, use **About → Manage Tsuki and module updates** or
**Plugins → Install or manage plugins** to switch to the built-in
launcher. This keeps installation and permission decisions outside the scene.
**F10** also opens the built-in launcher without disabling the sandbox.

**Ctrl+Shift+P** opens the host's plugin settings editor. Run `UI\Tsuki.exe --plugin-settings [ID]` to use it independently of the launcher scene. Isolated scenes can request the editor with `backend.plugins.showSettings()` or focus a visible core page by passing its ID. Trusted native scenes can also read [portable settings pages](../../docs/plugin-protocol.md#portable-plugin-settings) to build their own forms.

Use `ui\windows\install-rebuild.ps1 -StageOnly` from a Windows release workspace to test the selected bindings, backend, scene and embedded editor in a temporary package. This leaves the installed launcher and shortcut alone.

Open `UI\Tsuki.exe` in the stable package. The separate [`core.vrr` timing DLL and `core.launcher-ui` scene bundle](../../docs/core-plugins.md) must travel with their bindings.
`--smoke-test` checks the default launcher scene with temporary settings and discovery disabled, inserts a fixture app, and checks
that its full-width ID is selected and the shelf is enabled. Real pairing
uses a PIN entered on the selected host or QR approval on a compatible Amaterasu host. Close the video window to stop.

On Linux and Windows, use `--smoke-test-native` to exercise the external scene in a temporary native-mode profile.

In **Settings → Video**, enable **VRR** to show the timing profiles, four
numeric controls, and **Smooth VRR timing** inline. [Low Latency, Balanced and Smooth](../../docs/presentation-timing.md#adaptive-playout-on-wayland) use 4, 8 and 16 ms respectively. You can edit **Buffer allowance (ms)** to select a custom budget. Changes are saved per endpoint
and apply on the next connection. On a 120 Hz display the maximum preset is
120 FPS at fixed refresh, including with **Ultra Low Latency** enabled.
Enabling **VRR** changes the maximum to 116 FPS. Disabling it restores
120 FPS. Explicit and custom selections keep their saved rates.

When the package includes **FSR Frame Smoothing**, Video shows its switch
for all hosts. Frame smoothing currently requires VRR. The plugin shares **Frame interval tolerance (ms)** with
the current VRR profile. The switch saves through the same plugin settings
page as Plugins. See [FSR Frame Smoothing](../../docs/judder-repair.md).

**Frame pacing** applies only to synchronized
fixed refresh. **Ultra Low Latency** with V-Sync on uses the one-pending
handoff on a qualified Windows Composition output at fixed refresh. If VRR
was also requested but cannot be used, the launcher reports that separately
and keeps fixed-refresh Ultra Low Latency if the output qualifies.
Synchronized VRR prefers timed Composition below refresh and
guarded DXGI at full refresh. With **V-Sync** off, VRR uses tearing-capable
DXGI so frames can be shown without waiting for vertical blank.

Run the settings UI test with `qmltestrunner -import sdk/client/qml -input ui/windows/tests` (add
`QT_QPA_PLATFORM=offscreen` for a headless Linux run). Qualify focus, controller
navigation and actual presentation on the physical Windows handheld.

The launcher browses `_nvstream._tcp.local.` for five seconds at startup or
when a scan is requested, using the same qmdnsengine static library as the
VRR client (submodule `920c097ffa742e2968290f15d4dde6693aec02e5`). Choose a
candidate or enter an address manually. An advertisement does not initiate
pairing or establish trust. Grayscale and the F3 timing graph are saved by
IPv4 address and port in the current user's Qt settings. The overlay graphs
CPU submission intervals, not physical refresh timing. On Windows run
`--test-discovery`, `--test-settings` and `--smoke-test` on the GUI executable.

Windows streams and fixtures use the D3D11 shader presenter. With VRR and
V-Sync enabled, eligible Windows 11 systems submit via the compositional
swapchain API; standard playback uses DXGI flip-discard. Test in an interactive
session, not SSH session 0. The backend logs the API selected; a matched
independent flip is OS evidence, not an optical latency measurement.
Artwork for listed apps is loaded via the Rust backend’s pinned HTTPS channel;
only cover responses may be up to 8 MiB. Qt checks the raster dimensions before
decoding and stores bounded session thumbnails. Missing art keeps the tile.

For the current codec selector, GPU qualification, HDR output policy and
session-owned gamepad plugin see [Windows media](../../docs/windows-media.md).

### While streaming

Before starting a game, press **Ctrl+Alt+Shift+I** in the launcher or
**Start+Back+X** (the left face button on Xbox) on a connected controller.
Tsuki shows the active controllers in player order, with the battery,
connection and model information the driver provides. Choose a controller
and press **A** or **Enter** to feel a short vibration if supported.
**B** or **Esc** closes the list. This uses the bundled SDL3 input adapter.
The list stays in Tsuki's window. Checking a battery or identifying a pad
does not grant a scene or a plugin access to it.

Press **Ctrl+Alt+Shift+I** in the viewer, or hold **Start+Back+X** on
player one's controller when no menu has focus. Release the buttons. Tsuki
opens **Stream controls** in a separate launcher window.

* Move up or down to a setting. Use left or right to change the value, or
  use the shoulder buttons for steps of ten. Press **A** or **Enter** to
  review the change. **B** or **Esc** cancels it.
* You can edit settings the running plugins publish for live changes.
  Tsuki shows the plugin, key and old and new values before saving.
* With a supported gamepad you can send a single Guide press or switch
  the controller to mouse mode for this stream. With a saved game timing
  profile you can switch VRR and reconnect to the same game.
* Open **Connected controllers** to check battery and sharing status for
  each controller. Select **Identify** to feel a short vibration on a
  supported pad. If the active controller plugin supports extra readings,
  choose **Share this stream** to share touch, motion and battery data
  while the viewer has focus. Check the controller and plugin in the
  confirmation. **Stop sharing**, unplugging the controller or ending
  the stream revokes that choice. Saved profile permissions stay separate.

Each action requires a separate confirmation from you. The launcher keeps
these controls private from replacement scenes and plugin menus. See the
[viewer controls](../../sdk/runtime/viewer.md#trusted-launcher-controls)
for mouse buttons, scrolling and timing details.

### Launcher handoff implementation (partial parity)

Home, PCs and Settings share one launcher. Page Up/Down or the shoulders switch
sections; F11 is launcher-only. On an empty launcher, section cycling skips
Home until a library is available. The PC chooser accepts explicit IPv4 routes
and bounded mDNS suggestions. PC options can probe, rename or forget a local
entry (not revoke pairing). Pairing requests a transient four-digit PIN; the user does not need to type a host ID or fingerprint. Discovery alone never supplies app IDs.

With a compatible Amaterasu LAN host, the pairing dialog also displays a QR code for up to two minutes. Scan it from Tsuki with a phone on the same private IPv4 subnet. Verify the host address and certificate before signing in. The web interface reuses a valid session. Review the request, enter a client name and approve it. Wait for Tsuki to verify the host. Keep the QR code private and use the four-digit PIN on the host console if the phone cannot reach or verify the host.

`ui-library-v3` returns a complete pinned snapshot. Host identity is encoded as
hex UTF-8, not derived from the display name or address. App IDs stay decimal
strings in Qt. Selection, hidden/direct choices and the most recent 20 distinct
connected titles use identity-scoped keys. A failed refresh removes the old
library. Restoration rechecks the remembered identity; neither restore nor
View All Apps invokes direct launch. A stream rechecks identity, idle status
and app membership in the Rust session owner. Fullscreen launch uses the reference large poster and title; windowed launch uses
its compact layout. Artwork arriving during launch updates the poster. On Windows
the viewer stays hidden until the connection starts. Preflight shows the top warning
card only for applicable conditions (VRR unavailable, software decode, remote desktop
mouse mode or local audio fallback); only warnings add a 3.5-second reading interval.
The launcher hides only on the connection-start event. Closing/disconnecting does not send a remote quit.
After disconnect, the launcher refreshes the paired library so a retained game shows **Running** and **Resume**.
The library footer offers **Quit host game…** (Delete or the controller’s secondary action), even when another title is selected. After confirmation, the launcher shows the game’s cover and a **Quitting…** indicator until the host replies, then refreshes the library without direct-launching.
Validated covers stay in the launcher’s per-user disk cache by host identity and app ID.
With a [client protocol binding](../../docs/client-protocol.md), a v3 app row can
include a fourth column of hex-encoded UTF-8 JSON. The bridge exposes the optional
`fields` map of string arrays and `artworkRevision` string on each game. The
revision also partitions the cover cache. Replacement scenes using the cache
should call `artwork.setRevisions(games)` for each snapshot after any reset
and before looking up covers.
Ctrl+Alt+Shift+Q disconnects; E with the same modifiers also exits the launcher;
F toggles the submit-interval graph (F3 remains available).
Start + Back + LB + RB (Options + Create + L1 + R1 on DualSense) disconnects
locally when all four buttons are held on the same pad, even if it is not
the player-one pad or the viewer loses focus. The combined chord is not
sent to the host.
**Force gamepad #1 always connected** defaults on for new stream settings. It
attaches player one even if no pad is present at startup and requests host-side
controller persistence when the stream disconnects. An attached PlayStation
or Nintendo controller takes precedence over the forced Xbox-compatible
slot at launch. With or without that option,
a controller already attached during playback stays neutral on unplug and uses
its existing slot when it reconnects. Without background input enabled, an
unfocused viewer sends neutral state instead of forwarding gamepad buttons.

The authenticated snapshot also carries power capabilities, addresses, MAC,
HTTPS port and current game ID. Status polling does not supply library IDs.
Wake sends a magic packet to the saved authenticated MAC; sleep requires an
idle paired host, matching identity and explicit confirmation. The UI reports
acceptance, not proof of a power transition. Test Network uses common-c's
connectivity test, not a host firewall certification.

Resolution, FPS, exact kbps, PyroWave packet pace (zero = host default),
codec, HDR intent, decoder preference, display mode, V-Sync, pacing and VRR
are endpoint-scoped requests. Resolution and FPS reach authenticated launch,
transport setup and decoder/presenter validation. The client caps decode area
at 4K; bounded ingress is not a promise that all bitrate/mode combinations
will work. Active VRR requests borderless without replacing the saved mode.
The submitted-frame graph does not measure physical scanout.

On Linux, streams launched from the Tsuki window open on the display where
the launcher is shown. The launcher passes the Qt display name and logical
origin; the SDK uses the origin when Wayland exposes a different name through SDL.

Audio uses a bounded, disposable Opus multistream / SDL output for stereo,
5.1 or 7.1. Host speaker policy and inactive-window local mute are independent.
Keyboard, mouse and gamepad input use the active connection. Cancel during
launch closes a process control pipe; the Rust session owner tears down the
local transport and never treats cancellation as a remote quit. Optional VRR
diagnostics capture bounded presentation reports. Export only reads closed
recordings under Desktop/vrr-diagnostics and creates a local ZIP.

**Launcher controllers.** The default Windows build uses XInput (Xbox labels).
For PlayStation and Nintendo family detection, set `SDL3_DIR` to the root of
the SDL3 3.4+ Visual C++ development kit before running `build.cmd`. This
builds the launcher with SDL's mapped gamepads instead of XInput when SDL
initializes, and deploys the kit's x64 `SDL3.dll` next to the launcher. Devices
that present themselves as Xbox through a compatibility driver get Xbox
labels. Unknown mapped pads use Xbox-style positional labels. The current
profile's face swap changes both launcher labels and actions. The launcher
stops polling during stream handoff. Independently, the viewer uses its
bundled SDL2 runtime for mapped gamepads and falls back to XInput. The viewer automatically
announces Xbox, PlayStation (DualShock/DualSense), or Nintendo (Switch Pro/Joy-Con)
when recognized. The protocol reports controller families; the host chooses the
virtual model. Connect the desired pad before launch or resume so it can set
player one's identity. In addition to standard controls, the viewer forwards
PlayStation touchpad clicks and finger contacts on supported hosts with a
compatible virtual controller. See [session gamepad input](../../docs/windows-media.md#gamepad-input-on-linux-and-windows)
for rumble, adaptive triggers, lightbar, native haptics and controller speaker requirements.

### PyroWave calibration

With PyroWave selected, **Settings → Video → Calibrate PyroWave…** opens a
separate two-step wizard. Choose a paired online PC and a quality target. The
bandwidth test requires an idle Vibeshine host that advertises the authenticated
frame-shaped UDP probe and wire budgeting (10–500 requested FPS). The reported
budget is an observed passing rate under a bounded test, not a link speed or
playback guarantee. Packet pace is measured separately from the displayed image
budget, at the rate/pace pair used in the probe.

On Windows, build the adjacent `streaming-client-pyro.dll` with
`sdk/modules/client/pyro/build.cmd`. The [Linux Vulkan build](../../docs/linux-runbook.md#compare-pyrowave-decoding-on-steam-deck)
uses the linked SDK decoder. Both can benchmark generated SDR workloads in
4:2:0 and 4:4:4. The benchmark measures Vulkan parsing, decoding and readback.
Rendering, scanout and host encoding fall outside that measurement. The HDR
column requires confirmed active HDR on the default Windows viewer monitor.
Linux can play 10-bit HDR10 video on compatible surfaces and tone map to SDR.

Selecting a measured cell explicitly saves size, FPS, codec/chroma, HDR, manual
wire bitrate (including overhead) and packet pace as one endpoint-profile
update. Testing, Back, Cancel, and stale results do not save. Windows DLL
packaging, interactive HDR/controller behavior and a live paired Windows-host
calibration remain hardware qualification steps.

**Verification from the client checkout:**

```sh
cargo test --workspace --offline --locked
cargo test --manifest-path sdk/runtime/Cargo.toml --workspace --offline --locked
cargo test --manifest-path sdk/plugins/Cargo.toml --workspace --offline --locked
bash scripts/check-stream-mode.sh
python3 scripts/check-local-audio.py target/debug/tsuki
QT_QPA_PLATFORM=offscreen qmltestrunner -import sdk/client/qml -input ui/windows/tests
# Managed library, process wire and persistence checks (also exercises a disposable real companion):
project="$PWD/ui/windows/tests/bridge.pro"; build=$(mktemp -d); backend="$PWD/target/debug/tsuki"
(cd "$build" && qmake6 "$project" && make && STREAMING_TEST_PLUGIN_BACKEND="$backend" ./bridge)
# Real plugin UI, signed HTTPS fixture, virtual SDL gamepad, pointer and keyboard:
bash scripts/test-plugin-library.sh
# Qt Quick Test with real shell routing and fake pointer/keyboard/pad devices:
project="$PWD/ui/windows/tests/input.pro"; tests="$PWD/ui/windows/tests"; build=$(mktemp -d)
(cd "$build" && qmake6 "$project" && make && QT_QPA_PLATFORM=offscreen ./input -input "$tests")
# With SDL3 in pkg-config, the input runner also exercises a virtual SDL pad.

project="$PWD/ui/windows/tests/calibration.pro"; build=$(mktemp -d)
(cd "$build" && qmake6 "$project" && make && ./calibration)
```

Paired clients can resume the reported running app or explicitly quit it. The launcher checks the authenticated host and selected app; it does not require the device that originally started the game. Standard GameStream does not identify individual executions of the same app. See the [command-line entry points](../../docs/cli.md). Network-buffer repair, the full settings
ledger, complete translation coverage, direct Steam
Controller support, and warning overlays remain incomplete.

**Unqualified paths:** build the new Windows executable and companion provider
together; run a real paired playback, cancellation, wake/sleep and audio/input
loop; measure HDR/VRR on the actual display; compare controller-only navigation
and visual captures at handheld and wide sizes. Linux dummy audio and planar
video checks do not qualify Windows devices. No Linux GUI or macOS renderer
parity is claimed.

### Launcher Interface and About

Language, GUI display mode and reduced motion are local to the launcher.
Changing language retranslates the open launcher; see the
[translation provenance and coverage](translations/README.md). The launcher
starts windowed by default. A launcher-supported controller can enter fullscreen once
detected; F11 or the fullscreen action in Settings → Interface can override that for the current launcher
session without changing the saved mode or the viewer's display mode.
Reduced motion removes the page fade and shelf highlight movement.

About opens the setup guide and community in the browser. The launcher checks
[Tsuki releases](https://github.com/Nonary/Tsuki/releases) at startup and daily.
Turn automatic release checks off under **Advanced** to check only on demand.
Advanced → Tsuki update channel selects Stable or Pre-Release. The latter also
includes preview builds. Forks can set `TSUKI_UPDATE_REPO=owner/repository`
before running qmake. The checker accepts newer SemVer tags (optional `v`, no
`+` metadata) with an uploaded `TsukiSetup.exe` for Windows x64 or
`Tsuki-<Windows|macOS|Linux>-<x64|x86|arm64>-<version>.zip` for the current
platform.
Download opens the release page. Dismiss suppresses that version for this
feed and architecture. A newer release can still be offered.

The release lookup and browser handoff tests use loopback HTTP and a recorded
browser callback, not GitHub or an actual browser. Run from the client root:

```sh
project="$PWD/ui/windows/tests/integrations.pro"; build=$(mktemp -d)
(cd "$build" && qmake6 "$project" && make && QT_QPA_PLATFORM=offscreen ./integrations)
```

For a native Linux smoke build of the same Qt launcher, install Qt 6 (Quick, Controls, SVG), SDL3 and a Qt 6 static build of qmdnsengine. In an empty build directory run `qmake6 /path/to/ui/windows/ui.pro MDNS_PREFIX=/path/to/qmdnsengine/install && make`. Put `tsuki` beside the resulting `tsuki-launcher`. Plugin icons are bundled resources; Qt's SVG image format plugin and Controls Basic style must be included in distributed runtimes. [Material icon attribution](assets/material/README.md).

### Stream logs

Every stream started from the launcher gets a timestamped `stream-*.log` under
`%LOCALAPPDATA%\Tsuki\Tsuki\logs` (Qt's application-local data folder).
The launcher flushes backend stdout and stderr as they arrive, then records the
backend exit status or failure to start. If the launcher itself is killed, the
log can end without an exit record. The newest ten logs are retained, with an
8 MiB output budget per stream. Pairing, library responses, command-line
arguments and stdin are not recorded. Logs stay local; review before sharing.

Stream incidents from the backend use `incident {JSON}` on stderr. Each has
`level` (`warn` or `error`), `operation`, `message`, `reason`, and `outcome`.
Report the observation at the point of failure (parser rejection, failed OS
operation, transport stage/status), not a guess about the host or network. If a
provider supplies only a status code, say that no further detail was supplied.
Include the frame sequence and profile on live video processing failure. A
warning must state what was skipped, retried or substituted. Never include PINs,
keys, launch URLs, media payloads or raw command lines in new incident fields.

### Launcher module updates

With isolation on, stock Tsuki uses the compiled controls and a checked layout
from the launcher provider. Ordinary actions in these controls do not need
external scene approval. Use `--isolated-launcher` on Linux or Windows to run
a verified stock replacement in the offscreen worker instead. External scenes
use the same validated launcher actions without a prompt for every click.

If a protocol update requests new outbound access, automatic installation pauses
for that module. Open **Settings → About**, select the module and review the
change before choosing **Approve and update**. Other updates can continue.
A package can select a separate launcher by installing a `launcher-ui/1` binding in
`core-plugins/launcher-ui.json` and the matching `<id>.rcc` beside it. For
example, XanderFrangos Gamepad UI uses `core.launcher-ui.xanderfrangos.gamepad`.
When that launcher opens successfully, its companion overlays can select
their TV style automatically. The SDK shares the public launcher ID for
this purpose. Returning to the built-in launcher clears the selection.
An explicit Desktop or TV setting still takes precedence.
A matching packaged Qt helper can load in the restricted scene under the same
limits. Helpers that access devices, shared files or linked host symbols need
a brokered replacement for those operations.
Use the [SDK launcher actions](../../sdk/client/qt/README.md#launcher-actions)
for controller management and persistent stream settings from an isolated scene.

On Linux and Windows the [display worker](isolated/worker.cpp) runs the selected
external scene offscreen. The launcher sends focused input and receives
software-rendered frames up to 1920 × 1080. The [host bridge](isolated/hostbridge.h)
keeps pairing PINs, streaming credentials, device handles and the display in
Tsuki. A focused replacement launcher can open a known library, start pairing,
launch a validated game or play the local demo without an extra Allow dialog.
Tsuki displays the pairing PIN and QR code itself. The PC still has to approve
pairing. Forgetting a PC, putting it to sleep, quitting a remote game, sending
custom protocol values and enabling background gamepad input still require
confirmation. Command-line and Amaterasu service requests always use the
compiled scene while isolated.

**Persistent settings.** Stream defaults, saved-PC profiles, game overrides,
controller order and visibility, PC names, discovery, hidden games, direct launch
and session preferences are validated without a separate permission dialog.
Calibration tests and applying measurements still require confirmation.
Game overrides follow the authenticated library identity and the exact app ID.
After changing a controller list, use the new IDs returned by the app.
When a connection changes, Tsuki expires all aliases in the current list
and sends one notification after any pending action. A stale edit cannot
be submitted even if the number of connected devices stays the same.
Refreshing the list needs no approval. The launcher relies on
existing navigation samples and does not poll the companion for devices.
Enabling sensor and feedback sharing requires an eligible device and separate approval
for the selected provider. See the [controller launcher](../../examples/providers/controller-launcher/).

**Network and resources.** Wake uses a saved PC with a valid remembered
MAC. Only a `canWake` flag crosses the bridge for wake. The scene exposes
the same bit as `lastInfo(ep).mac === true` to support older presence checks.
It omits the field when wake is unavailable. The connectivity test runs
Tsuki's existing public network check. It cannot test a host's firewall.
The app reviews each test or wake action. A PC status probe on a saved
endpoint reports only unverified pairing and game activity. The [public protocol subset](../../docs/sdk-extensions.md#isolated-launcher-requests)
also covers declared paired reads and stream fields. The host re-encodes
cover thumbnails and sends rounded display rates for the FPS presets.

**Application controls.** In an isolated launcher, use **F9** or
**Start+Back+Y** (the north face button on Xbox) to open **Launcher tools**
without leaving the current scene. Use the D-pad or arrow keys to select
an action, **A** or **Enter** to use it, and **B** or **Esc** to return.
The shortcut uses the bundled SDL3 input adapter.

* Open the trusted plugin editor, check for Tsuki updates or open a release
  page, the setup guide or community page in your browser.
* Turn frame recording on or off for the current authenticated PC. With no
  active library, this changes the default for PCs without saved video
  settings. The preference applies on the next stream, including resumes.
* Export the latest recording as a ZIP or open the diagnostics folder.
  Review hardware and connection details before sharing the file. The scene
  receives no recording setting, directory, archive or browser control.

**Ctrl+Shift+P** opens the trusted plugin editor directly. **F10** switches
to the compiled launcher for recovery and rollback. Isolated scenes can
preview core settings and remember their own
language, window mode, controller fullscreen preference, reduced motion and
integer interface size (80–150 percent). The host owns the visible window.
Changing its mode after startup needs a recent gesture in the focused
launcher. The optional demo setting lasts only for that scene process.
The worker's `launcherPreferences.restrictedScene` is true. Session plugin
identifiers, names and revisions stay with the trusted app, along with the
sandbox, draw GPU, local-filter GPU and guest administrator switches.
On Linux, an isolated scene gets a read-only snapshot of the active timezone
rules at startup. QML clocks can use local dates and daylight saving time.
An offset of zero is valid. Restart the scene after changing the system zone.

To accelerate custom shaders on Linux or Windows, open **Plugins → Core → GPU for custom
shaders** and select a draw library and GPU. This appears for compatible
installed providers while isolation is enabled. The choice applies on the
next stream and persists across updates to that library. Its companion
callbacks share driver access. Select **Software only** to remove the grant.
See the [SDK upscaling example](../../sdk/client/examples/draw/README.md#custom-upscaling).

For an isolated picture effect that reads external shaders, select **Choose
files** under **Optional shader files**. For example, Scaler's LS1 mode can
use the shader DLL from your own installation of Lossless Scaling. On Linux,
use the system vkd3d-shader library or select a local translator in the review
dialog. The worker receives the selected files, including any code they contain.
It gets no access to their directories. Confirm the effect ID and paths before
sharing. Only one selection is saved. Updating the effect or changing the files
requires a new review. **Forget files** or changing that effect's GPU removes
the selection for subsequent streams.
The active packaged launcher can also submit its own [settings page](../../examples/providers/README.md#swap-the-ui)
without a separate prompt. Tsuki validates the overrides and resets, and the
companion rechecks ownership and revision before saving. Only the
trusted application can change other providers or manage installations.

Linux uses Bubblewrap with the SDK process filter. It needs Python 3,
`libseccomp`, `ldconfig`, `readelf`, system Qt 6 Quick and its offscreen
platform plugin. Windows uses the companion's AppContainer launcher and Qt
offscreen plugin. If isolation cannot start, use the built-in recovery
launcher. Tsuki never retries an external scene in the host process.

For a Linux package test, run `tsuki-launcher --smoke-test` with the external
binding selected. This calls its `smokeShelf()` and checks frame delivery
with discovery disabled. The optional [Gamepad UI test](tests/gamepad_launcher.pro)
uses a simulated PC, library and controller input. Build in a separate directory
with `qmake6 /path/to/Tsuki/ui/windows/tests/gamepad_launcher.pro && make`,
then run `./test-gamepad-launcher /path/to/package/core-plugins`. The
[confinement test](tests/test_isolated_confinement.py) checks Linux worker
access and the [bridge tests](tests/isolated_bridge.pro) cover host requests,
confirmation, pairing PIN privacy and preference isolation on Linux and
Windows. That fixture exercises the Qt bridge in one process and uses
temporary copies of its own executable as the companion. On Windows set
`QT_QPA_FONTDIR` to the absolute `ui/windows/assets` directory for this
offscreen test. Without a font, oversized replacement glyphs can cause
the app to reject a long request that cannot be shown in full. The
[launcher action test](tests/test_launcher_actions.py) drives the same RCC
in linked and isolated modes with full process restarts and a disposable
profile. The [measurement script](tests/measure_gamepad_launcher.py) compares
the same fixture built against two worker revisions.

The signed `core.launcher-ui` resource includes `launcher-defaults.json`.
The optional version 1 document lists language choices and can set initial
window mode, controller fullscreen, reduced motion and recent list length
(1–20). Keep an English entry. Translation strings live in
`launcher-languages.json`. An older scene without defaults uses the packaged
fallback. Existing user preferences take precedence. The application controls
profile storage, discovery permission, command validation and recovery.

The [launcher input provider](../../sdk/client/qt/README.md#signed-launcher-input)
updates separately from both the launcher scene and playback input.
The standalone `--plugin-settings` editor retains bundled controls.

### Isolated macOS launcher

Build the Qt launcher and place the matching backend in `Contents/MacOS/tsuki`.
From this directory run `bash isolated/package-apple.sh /path/to/tsuki-launcher.app -`
before signing the outer app. Use the same Qt installation for qmake and
macdeployqt. The dash selects local ad hoc signing. Production signing and
publisher verification are separate release steps.

The helper under `Contents/Helpers/Scene.app` has only App Sandbox enabled.
The launcher verifies its signature, identity and exact entitlements. It reads
a regular RCC file of at most 64 MiB from `Contents/Resources/core-plugins`
without following symlinks and sends the bytes to the helper over a pipe.
The worker registers the resource inside its own container and uses the
offscreen Qt platform. The trusted launcher owns the window, user confirmations
and stream launches. A failed scene falls back to the compiled UI. In
`--smoke-test` mode failure is reported instead.

For local qualification, run the signed launcher with `--smoke-test` and check
for the selected external binding. Compile `tests/test_apple_sandbox.cpp` with
Qt Core, Security and CoreFoundation and pass the paths to the signed scene
executable and outer launcher. It uses a temporary settings directory.
