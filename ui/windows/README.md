# Tsuki launcher

Tsuki uses a single minimal dark interface with [Inter](assets/Inter-OFL.txt) and a crescent moon icon. [View desktop and handheld screenshots](../../docs/ui-captures/README.md).

* **PCs** shows the selected host’s status and next action. Press **F5** or **Y** on a default Xbox layout to look for hosts. **Add PC** checks an address and optional port. Use **Options** for other host actions.
* **Library** shows the selected title, host, stream settings and **Play** or **Resume**. Press **Ctrl+F** to filter a multi-game library by words in the title. Press **Esc** to clear the filter and return to the previous selection. **Menu** or **X** opens details.
* **Settings** has a searchable desktop layout and a larger controller layout. With a controller attached, use a controller or touch to open the larger form. **Ctrl+F** searches desktop settings. The footer follows the controller family and face button mapping.

Tsuki uses the [SDK Qt adapter](../../sdk/client/qt/README.md) with its Rust backend. Keep `sdk/client/qt` and `sdk/client/qml` beside the app source when copying build inputs. On Linux, the launcher opens `moonlight-7` in its own directory. On Windows, `UI\Moonlight7.exe` opens `moonlight-7-ui-backend.exe` in the package root. Switching hosts clears the library. Only an authenticated response supplies app IDs. Qt preferences never store pairing PINs or keys. The existing Moonlight 7 executable names, Windows package directory, desktop shortcut path and settings IDs stay in place for compatibility.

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
from application releases. GitHub builds default to **Stable**. **Canary**
builds run every four hours. **Pre-Release** follows Canary by seven days
and **Stable** by fourteen days. Until the first promotion, Tsuki uses the
bundled modules. Each channel keeps its own selections and rollback history.
Switching channels takes effect the next time each module starts. Restart
Tsuki when convenient to pick up all changes. The current stream continues.

Check all configured modules or choose one to inspect its version, update it
or roll it back. The launcher shows failed checks independently. If an operator
sets `STREAMING_MODULES` to [custom sources](../../sdk/modules/README.md), the
launcher uses those pins and hides the GitHub channel selector.

Automatic module updates start **Off**. Choose **Notify only** to show available
updates or **Install updates** to allow the SDK to select compatible releases.
The launcher checks the SDK schedule at startup and every minute while enabled.
It does not need a separate service running after exit.

**Settings → Plugins** manages the installed library, available plugins and their
repositories. The bundled collection can be browsed and installed offline. Install a
plugin, then enable it when you want to use it in a stream. Configuration and enablement
are saved by the companion backend, not in the launcher’s session. No module folders or
key files are needed. See [plugins, storage and trust](../../docs/plugins.md).

**Ctrl+Shift+P** opens the host's plugin settings editor. Run `UI\Moonlight7.exe --plugin-settings [ID]` to use it independently of the launcher scene. Custom scenes can call `backend.plugins.showSettings()` or read [portable settings pages](../../docs/plugin-protocol.md#portable-plugin-settings) to build their own forms.

Use `ui\windows\install-rebuild.ps1 -StageOnly` from a Windows release workspace to test the selected bindings, backend, scene and embedded editor in a temporary package. This leaves the installed launcher and shortcut alone.

Open `UI\Moonlight7.exe` in the stable package. The separate [`core.vrr` timing DLL and `core.launcher-ui` scene bundle](../../docs/core-plugins.md) must travel with their bindings.
`--smoke-test` loads the native QML scene with temporary settings and discovery disabled, inserts a fixture app, and checks
that its full-width ID is selected and the shelf is enabled. Real pairing
uses a PIN entered on the selected host’s Sunshine PIN page. Close the video window to stop.

In **Settings → Video**, enable **VRR** to show the timing profiles, four
numeric controls, and **Smooth VRR timing** inline. Changes are saved per endpoint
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

### Launcher handoff implementation (partial parity)

Home, PCs and Settings share one launcher. Page Up/Down or the shoulders switch
sections; F11 is launcher-only. On an empty launcher, section cycling skips
Home until a library is available. The PC chooser accepts explicit IPv4 routes
and bounded mDNS suggestions. PC options can probe, rename or forget a local
entry (not revoke pairing). Pairing requests a transient four-digit PIN; the user does not need to type a host ID or fingerprint. Discovery alone never supplies app IDs.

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

On Windows, build the adjacent `moonlight7-pyro.dll` with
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
python3 scripts/check-local-audio.py target/debug/moonlight-7
QT_QPA_PLATFORM=offscreen qmltestrunner -import sdk/client/qml -input ui/windows/tests
# Managed library, process wire and persistence checks (also exercises a disposable real companion):
project="$PWD/ui/windows/tests/bridge.pro"; build=$(mktemp -d); backend="$PWD/target/debug/moonlight-7"
(cd "$build" && qmake6 "$project" && make && M7_TEST_PLUGIN_BACKEND="$backend" ./bridge)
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

About opens the setup guide and community in the browser. Update checks are
manual; Advanced controls whether they include prereleases and nightlies. A
release build can set `MOONLIGHT7_UPDATE_REPO=owner/repository` in the build
environment before invoking qmake (or `build.cmd`). Point it at a public GitHub
repository publishing **Moonlight 7** releases, not Moonlight Qt. The checker
accepts newer SemVer release tags (optional `v`, no `+` build metadata) with
an uploaded `Moonlight7-Windows-<x64|x86|arm64>-<version>.zip` for the build's
architecture. Without a configured source, private builds make no request
and report that no source is configured. Download opens the release page; it
does not install, save, or dismiss an update. Dismiss suppresses that version
for this feed and architecture; a newer release can still be offered.

The release lookup and browser handoff tests use loopback HTTP and a recorded
browser callback, not GitHub or an actual browser. Run from the client root:

```sh
project="$PWD/ui/windows/tests/integrations.pro"; build=$(mktemp -d)
(cd "$build" && qmake6 "$project" && make && QT_QPA_PLATFORM=offscreen ./integrations)
```

For a native Linux smoke build of the same Qt launcher, install Qt 6 (Quick, Controls, SVG), SDL3 and a Qt 6 static build of qmdnsengine. In an empty build directory run `qmake6 /path/to/ui/windows/ui.pro MDNS_PREFIX=/path/to/qmdnsengine/install && make`. Put `moonlight-7` beside the resulting `Moonlight7`. Plugin icons are bundled resources; Qt's SVG image format plugin and Controls Basic style must be included in distributed runtimes. [Material icon attribution](assets/material/README.md).

### Stream logs

Every stream started from the launcher gets a timestamped `stream-*.log` under
`%LOCALAPPDATA%\Moonlight7\Moonlight7\logs` (Qt's application-local data folder).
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
