# Session gamepad input and Windows media

## Verify sandboxed updates on Windows

Use an unpacked Windows build with matching `tsuki.exe` and `tsuki-ui-backend.exe`, plus the deployed `UI` folder. When the backend uses SDL2-compat, put its matching `SDL3.dll` beside both backend executables. The Qt launcher has its own copy under `UI`. Run from a signed-in desktop so the offscreen AppContainer can initialize and DXGI can present the demo.

Point the test at the unsigned worker packages and launcher RCC for the backend target. Use the release filenames, such as `client.launcher.ui--x86_64-pc-windows-gnu.bin`. The test signs the artifacts with a temporary key, uses a disposable profile, checks playback and launcher recovery, and verifies all three executable hashes after rollback.

```powershell
python -B scripts/test-worker-updates.py stage/tsuki.exe artifacts --qt stage/UI --dxgi
```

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
