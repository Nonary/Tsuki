# Session gamepad input and Windows media

## Verify sandboxed updates on Windows

Use an unpacked Windows build with matching `tsuki.exe` and `tsuki-ui-backend.exe`, plus the deployed `UI` folder. When the backend uses SDL2-compat, put its matching `SDL3.dll` beside both backend executables. The Qt launcher has its own copy under `UI`. Run from a signed-in desktop so the offscreen AppContainer can initialize and DXGI can present the demo.

Point the test at the unsigned worker packages and launcher RCC for the backend target. Use the release filenames, such as `client.launcher.ui--x86_64-pc-windows-gnu.bin`. The test signs the artifacts with a temporary key, uses a disposable profile, checks playback and launcher recovery, and verifies all three executable hashes after rollback.

```powershell
python -B scripts/test-worker-updates.py stage/tsuki.exe artifacts --qt stage/UI --dxgi
```

### Check the real Qt scene from an interactive Windows desktop

Use a normal PowerShell window on the signed-in desktop. Run from the
Tsuki source root with Python 3 and the matching Qt 6 `rcc.exe` on PATH.
Use a clean unpacked test package in `stage`, separate from any installed
copy. Include `tsuki-ui-backend.exe` and its dependencies, `UI\Tsuki.exe`,
its deployed Qt DLLs and QML imports, and `UI\platforms\qoffscreen.dll`.
The command builds the independent controller demo in a temporary copy.
It runs the actual graphical worker under AppContainer. No desktop ACL
change, live PC or paired session is needed.

```powershell
@'
import os, shutil, subprocess, tempfile
from pathlib import Path
demo = Path("examples/providers/controller-launcher").resolve()
with tempfile.TemporaryDirectory() as folder:
    profile = Path(folder)
    package = Path(shutil.copytree("stage", profile / "package"))
    ui = package / "UI"
    bindings = ui / "core-plugins"
    bindings.mkdir(exist_ok=True)
    shutil.copy2(demo / "launcher-ui.json", bindings)
    scene = bindings / "core.launcher-ui.controller-demo.rcc"
    subprocess.run(["rcc.exe", "--binary", demo / "scene.qrc", "-o", scene], check=True)
    env = {k: v for k, v in os.environ.items() if not k.startswith(("STREAMING_", "TSUKI_", "QT_", "QML_"))}
    for key in ("HOME", "APPDATA", "LOCALAPPDATA", "TMP", "TEMP"):
        env[key] = str(profile)
    env.update(STREAMING_CORE_SANDBOX="on", QT_FORCE_STDERR_LOGGING="1",
               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
               QT_QPA_FONTDIR=str(Path("ui/windows/assets").resolve()), QML_DISABLE_DISK_CACHE="1")
    run = subprocess.run([ui / "Tsuki.exe", "--smoke-test"], cwd=ui, env=env,
                         capture_output=True, timeout=90)
    print(run.stderr.decode(errors="replace"))
    marker = b"isolated external core.launcher-ui.controller-demo (launcher-ui/1)"
    if run.returncode or marker not in run.stderr or b"RGB32" not in run.stderr:
        raise SystemExit("Isolated Qt scene did not return its first frame")
'@ | python -B -
if ($LASTEXITCODE -ne 0) { throw "Qt worker qualification failed" }
```

This checks that the independent QML scene renders its first frame.
A linked scene, a synthetic peer or the bundled recovery view cannot pass
the marker check. A worker exit of `0xc0000142` during USER32 initialization
leaves this check unverified. Keep isolation enabled when recording failures.

### Compare the same Qt resources in AppContainer and linked mode

The [interactive Windows test](../ui/windows/tests/test_windows_launcher.py)
uses the packaged Qt worker, the real sandbox supervisor and an offscreen
trusted test host. Use only a clean test package and the published test
resources. The comparison explicitly loads those trusted fixtures in the
host for the linked run. A failed AppContainer run cannot count as a pass.

Run from the Tsuki source root on the signed-in desktop with a matching
x64 Qt and MSVC developer environment, a full CPython installation with
development headers, and the same qmdnsengine paths as the UI build.
Set `MDNS` and `MDNS_LIB` to absolute paths. Keep the package in `stage`
as for the smoke check. Use a fresh build directory.

```powershell
$source = (Resolve-Path ui/windows/tests).Path
$python = python -c "import sys;print(sys.base_prefix)"
$rcc = (Get-Command rcc.exe).Source
New-Item -Type Directory qt-actions | Out-Null
Push-Location qt-actions
try {
    qmake "$source/launcher_actions.pro" CONFIG+=release CONFIG+=synthetic_display "MDNS=$env:MDNS" "MDNS_LIB=$env:MDNS_LIB"
    if ($LASTEXITCODE) { throw "qmake failed" }
    nmake /NOLOGO release
    if ($LASTEXITCODE) { throw "Qt test build failed" }
    cl /EHsc /std:c++17 /MD "/I$python/include" /Femock-companion.exe "$source/launcher_companion.cpp" /link "/LIBPATH:$python/libs"
    if ($LASTEXITCODE) { throw "Companion build failed" }
} finally { Pop-Location }
python -B "$source/test_windows_launcher.py" --package stage --host qt-actions/release/test-launcher-actions.exe --companion qt-actions/mock-companion.exe --rcc $rcc
if ($LASTEXITCODE) { throw "Qt launcher comparison failed" }
```

The optional `synthetic_display` flag needs Qt private development headers
and delivers a display event only to the offscreen platform. Tests use a
temporary package, private INI and synthetic PC, controller, calibration
and streaming responses. Wake-on-LAN checks the exact packet before
transmission. The test intercepts that write and sends no broadcast.
The editor uses the test package's actual settings manager. The interrupted
scene and editor test are isolated-only cases.

### Verify an isolated QML helper and signed stock update

The [scene package test](../ui/windows/tests/test_windows_scene_packages.py)
requires the same test package, Qt kit, and OpenSSL on PATH. The helper DLL
is built from the SDK test source. The linked comparison runs this trusted
fixture in process. Do not substitute an unreviewed DLL.

```powershell
$helperProject = (Resolve-Path sdk/client/qt/tests/scene_helper.pro).Path
New-Item -Type Directory qt-helper | Out-Null
Push-Location qt-helper
try {
    qmake $helperProject CONFIG+=release
    if ($LASTEXITCODE) { throw "qmake failed" }
    nmake /NOLOGO release
    if ($LASTEXITCODE) { throw "Qt helper build failed" }
} finally { Pop-Location }
python -B ui/windows/tests/test_windows_scene_packages.py --package stage --helper qt-helper/release/fixture-policy.dll --rcc (Get-Command rcc.exe).Source
if ($LASTEXITCODE) { throw "Scene package comparison failed" }
```

The test checks the same DLL and resource in both modes, removes the
helper from the selected path and requires the worker to fail. It then
creates a local test publisher and signs the stock Qt scene in a temporary
profile. The isolated launcher must render it, the built-in recovery view
must remain available, and rollback must discard the update. A deliberate
invalid sidecar in the test copy confirms the native launcher uses the
signed scene while selected and refuses the damaged copy after rollback.

### Check launcher authorization with a synthetic peer

The [wire fixture](../ui/windows/tests/test_wire_host.py) uses the real
trusted display protocol, launcher broker and confirmation window. Each
scene starts a separate synthetic peer. It sends one blank frame and a
fixed sequence of requests. The runner copies its inputs to a temporary
directory and uses a private test profile. This checks host authorization
without an interactive desktop. It does not run QML or contact a real PC.

* Check that declining and closing a worker leave the last approved
  bitrate in place.
* Check input order and two mock plugin settings pages. Only the selected
  scene gets its edit revision. Refuse a different owner, an invalid value
  and stale changes. Simulate a store conflict and require fresh approval
  after reloading. The test observes the editor request without opening it.
* Reorder two mock controllers and hide one. Reject duplicate or expired
  handles and unavailable sensor access. Change the simulated device list
  during a prompt and check that only one refresh notice reaches the peer.
* Decline, complete and cancel discovery. The mock supplies an explicit
  host list, so discovery never starts multicast. Cancel a pending read,
  select a game and check that a second library cannot see its cached art.
* Capture one approved Wake-on-LAN packet in memory for a saved PC.
  Reject an unknown PC, a supplied MAC and an address changed during review.
  Verify the approved connectivity test receives only the saved address.
* Approve settings for a game in the mock library. Check the public fields,
  overflow list, approved invocation data and resulting launch arguments.
  Clear the override without changing the PC profile.
* Check a mock stream's startup messages and input ownership, then
  disconnect locally. Verify that the remote quit command was never sent.
* Restore and refresh the library. Refuse an identity mismatch, a stale
  session handle and changes made while a selection is under review.
  Verify direct launch, hidden games, isolated-session preference and
  removal of the saved PC.
* Decline pairing, then cancel while the host displays synthetic pairing
  data. Check that the peer gets only the public probe status. Verify the
  exact demo, sleep, seat-quit and console-quit arguments in local receipts.
* Stop a simulated bandwidth test. On a second run, use Back and repeat
  the decoder test without remeasuring bandwidth. Refuse to apply results
  after the profile changes, then verify and save after a fresh approval.
* Exit the host process. A new host reopens the profile and checks
  discovery and the PC name. A fresh isolated peer reads the saved bitrate,
  overlay, VRR and button mapping through `loadStream`. Private diagnostics
  must stay out of peer replies.

The [test-only header](../ui/windows/tests/wire_fixture_paths.h) replaces
the final UDP write with an in-memory capture. A recording companion
handles library, artwork, device, network and stream calls. The launcher
still starts the peer through the production sandbox.

The test checks the plugin manager's busy state and diagnostic details on
the trusted side. The peer receives filtered snapshots and edit results.
This does not establish how a QML scene displays those results.

Build in a new directory with x64 MSVC and the launcher's Qt environment.
In a developer command prompt, set `TESTS` to the absolute
`ui\windows\tests` directory, `MDNS` and `MDNS_LIB` to the same qmdnsengine
inputs as the launcher, and `PACKAGE` to a disposable Windows test build.
The package needs `tsuki-ui-backend.exe` and its dependencies plus
`UI\platforms\qoffscreen.dll`. The synthetic peer must never be installed.

```bat
qmake "%TESTS%\wire_host.pro" CONFIG+=release "MDNS=%MDNS%" "MDNS_LIB=%MDNS_LIB%"
nmake /NOLOGO release
cl /nologo /W4 /WX /O1 /TC /MT /Fowire_peer.obj /Fewire_peer.exe "%TESTS%\wire_peer.c" /link kernel32.lib advapi32.lib /ENTRY:mainCRTStartup /SUBSYSTEM:WINDOWS /DYNAMICBASE /NXCOMPAT
set "QT_QPA_FONTDIR=%TESTS%\..\assets"
python -B "%TESTS%\test_wire_host.py" release\host-wire.exe --peer wire_peer.exe --package "%PACKAGE%"
```

The Windows worker verifies AppContainer membership, job and pipe handles,
low integrity, no elevation and zero capabilities. It does not import
USER32. On Linux use `qmake6` and `make` for the same project, then run
`python3 -B /path/to/test_wire_host.py ./host-wire`. The worker runs the
same synthetic protocol inside the normal Bubblewrap launcher sandbox.

## Gamepad input on Linux and Windows

The viewer detects SDL2-mapped gamepads before launch and starts
sending their state only after the native transport connects. It announces
the Xbox, PlayStation, Nintendo or Steam family. On Windows, XInput fallback
uses Xbox. Unrecognized SDL pads use the protocol's unknown type unless
a forced Xbox slot is in use. DualSense has highest priority, followed by
other PlayStation, Nintendo and Steam pads, then built-in Xbox-style pads.
The default SDL source selects player one. The host chooses the virtual
model for that family. For Mac hosts see the
[SDK profile table](../sdk/modules/usbip/README.md#choose-the-virtual-controller).
Ordinary controller translation requires no USB export on the client.

Buttons, sticks, analog triggers and SDL-mapped paddles and Misc1 are
forwarded. Guide stays local. The viewer can send a touchpad click even
when SDL provides no finger contacts. PlayStation pads support a touch
surface with up to two contacts. Steam pads can expose two independent
surfaces. Contacts require controller touch support on the host and a
compatible virtual pad. Connect the pad before starting or resuming the viewer.
When the host requests it, the viewer enables supported gyro and
accelerometer sensors, reporting the same units as M6. Battery reporting uses
M6's coarse SDL2 levels, not an exact charge percentage.

On compatible SDL gamepads, the viewer applies host rumble, trigger rumble,
and lightbar updates to player one. DualSense and DualSense Edge also accept
adaptive trigger effects. Native waveform haptics and game-directed speaker
PCM require a compatible host virtual DualSense and the matching client-side
renderer from M6. Wired playback uses the controller's four-channel USB audio
endpoint, via WASAPI on Windows and ALSA on Linux (requires ALSA development
files at build time), not the default sound device. Bluetooth uses M6's HID
renderer; support depends on the HID
stack and the controller accepting the corresponding reports. A working
renderer is advertised at player-one arrival; reconnect the stream after
changing the physical controller or its audio connection. Normal game audio
is separate from the controller speaker stream.

Once player one is attached, unplugging the last pad sends neutral state
without removing the host's virtual device. A reconnected pad uses the same
slot. **Force gamepad #1 always connected** can create an Xbox-compatible
slot without a local controller. A connected PlayStation or Nintendo pad
takes precedence at launch or resume. In either case the setting requests
retention across disconnects and sends a neutral release on exit. Actual
retention depends on the host. If you
change controller families during a stream, reconnect to apply the new identity.
Focus loss sends neutral state unless background input is enabled. Failed
reports are retried and stop attempts a final release.
Run `tsuki.exe input-status` in the Windows desktop session to identify
the selected source; test the full path with a paired app that shows buttons,
triggers and both sticks.

## Windows media

Windows defaults to a host-advertised 4:2:0 profile and prefers D3D11VA for
standard codecs. The shelf’s Video selector can request an exact profile. A
10-bit codec does not imply PQ: the frame’s `hdrActive` travels with the RTP
identity through reordering. A PQ output is selected only on an active PQ
monitor; otherwise PQ/BT.2020 is tone-mapped to SDR/BT.709. A software
fallback for standard codecs keeps negotiated depth, chroma, and reference
recovery. The PyroWave-specific renderer lives in `sdk/modules/client/pyro/renderer.cpp`
and is built as `streaming-client-pyro.dll`. Its contract is the packet map and
critical prefix from the backend, the public PyroWave codec API, and tightly
packed Y/Cb/Cr output for the shared presenter. It uses the pinned Qt **wire
parser**. The Vulkan codec still performs synchronous readback. For scheduled VRR
and fixed-refresh ULLM on Windows, the 10-bit renderer can write the three planes directly into
mapped D3D11 input textures, saving a second full-frame copy before presentation.
This requires a compatible GPU shader, tightly packed rows, and no pending frame
using those textures. Older DLLs, incompatible mappings, and operations that
need CPU pixels keep the ordinary buffered path.

On Windows, build `sdk\modules\client\pyro\build.cmd` and run
`sdk\modules\client\pyro\test-renderer.cmd` before publishing. The [SDK build](../sdk/runtime/README.md#verify-on-windows)
compiles the pinned codec and framing directly with x64 MSVC and Qt 6 qmake. The test uses an independent
encoder to exercise all four profiles, check negotiated sample values and plane
sizes, drop detail and critical packets, and verify recovery on a complete
frame. It requires Vulkan but no pairing or display window.

The Windows viewer opts into physical pixels before SDL creates a high-DPI
window. The D3D11 presenter uploads the packed stream pixels to a separate
shader texture (honoring the mapped row pitch) and draws into a physical-size
render target. Standard playback uses a five-buffer DXGI flip-discard swapchain. It preserves aspect ratio on
resize. SDR uses RGBA8; 10-bit streams retain RGB10A2 and the existing output
color policy. Both live streams and the local demo use this path. Stream logs
report the stream, client and swapchain dimensions at setup.

With VRR and V-Sync enabled on a qualified output below refresh, the backend
requests a Windows compositional swapchain. At the VRR ceiling it prefers
guarded DXGI. **Ultra Low Latency** (also `--ultra-low-latency` for `stream`
and `demo-video`) additionally requests scheduled Composition with V-Sync on
and VRR off. After warm-up, a matched display event admits the next frame;
a newer decoded frame replaces one still waiting locally. No tearing is requested.
The maximum preset follows the display at fixed refresh, including with Ultra
Low Latency enabled. Only VRR lowers that preset (120 to 116 FPS at 120 Hz).
Explicit and custom rates stay unchanged. V-Sync off keeps the ordinary presentation path.
The actual output and driver must qualify for independent flip; otherwise
playback uses normal presentation. `MOONLIGHT_VRR_COMPOSITION=0` forces the
fallback for diagnostics. The shader draws into an available registered displayable texture;
`IPresentationManager::SetTargetTime` takes the pacer's absolute QPC deadline
in 100-ns units. The renderer normally submits prepared pictures immediately.
If three successive matched VRR flips arrive more than 1/16 of the submission lead early, it holds
subsequent prepared frames until shortly before their deadlines. Windows
keeps up to 1.6 ms of lead, limited to a fifth of a refresh. Windows
flips a submitted picture without waiting for its target, so this hold
is the only thing that applies the playout buffer. It therefore runs to
the full deadline, not one stream period. The deadline already includes
time the picture spent queued for decode, so a backlogged picture waits
less or not at all. A deadline beyond the 40 ms queue horizon is never
held. A PyroWave repair hold also ends 25 ms after the picture's first
packet. This applies to scheduled VRR with Smooth VRR timing on or off.
While a picture is held, the following ones wait as encoded units. The
Windows ingress queue reserves a full 1 MiB for each of its four slots, so
a deep buffer at a high bitrate does not overflow it and request an IDR.

Near the refresh ceiling, the pacer spaces frames from the last accepted
deadline. It recovers small timing errors gradually so a short and long
pair does not keep adding delay. A run at the panel rate can spend the
remaining headroom and then resume full speed. The [interval-feedback controller](presentation-timing.md#interval-feedback-playback) limits phase correction per frame. The queue horizon remains 40 ms.

Buffer setup counts against the hold. The renderer checks the remaining
time immediately before `Present` so setup cost cannot accumulate.
On a qualified early-flip path, tight handoffs finish against QPC for
at most 500 µs or one sixteenth of a refresh, whichever is shorter.
Timer overshoot consumes that window. If matched flips still arrive
early, the window can grow to a tenth of a refresh, capped at 1 ms.
The renderer then spaces consecutive enqueues using up to one
refresh margin of the submission lead. It retains at least three
quarters of that lead. When the last two submissions have matching
flips, spacing can follow a quarter of the change in upload time,
limited to one eighth of the refresh margin.
An epoch reset or 250 ms without fresh flips requires new evidence before
the renderer waits again. The original target stays in the trace and the
plugin still receives the actual enqueue time.
Five buffers are storage, not a requested queue depth. If all are busy the
frame is skipped instead of waiting for retirement. Only independent-flip
records matching the surface, output and present ID feed display timestamps
back to the pacer. A successful enqueue by itself is not a displayed frame.
Unsupported configurations log the DXGI fallback. The additional Windows-only Rust
bindings and embedded worker use separate Cargo lockfiles. Refresh the offline
vendor tree from the application root with
`cargo vendor --locked --sync sdk/runtime/Cargo.toml`. No presenter DLL needs to be shipped.

On an interactive, independent-flip-capable 4K Windows desktop with no stream
active, run `ui\windows\tests\test-vrr-presentation.ps1 -Backend <exe>` to
exercise VRR, standard DXGI, and the Ultra Low Latency path and fallback,
including pixel readback.
