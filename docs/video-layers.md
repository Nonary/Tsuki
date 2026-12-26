# Moonlight 7 receiving-side layers

`session::stream` checks pinned host identity and the chosen app. Both a live
session and `video-fixture` enter `with_output` and `Playback::process`.
The viewer process owns the window, input pump, decoder and frame storage;
no video plugin gets pairing keys, a launch callback or a remote Quit handle.

| Layer | Implemented | Remaining parity gate |
|---|---|---|
| Host/catalog | Qt host entry and paired Rust app list, explicit fingerprint/PIN | Discover candidates without trusting advertisements; fetch bounded cover art over pinned HTTPS and cancel requests on host change. |
| Settings | The backend reads each provider’s declared fields and overrides on open. The launcher and standalone editor share the same contract. | Per-PC stream profiles and provider preferences have separate scopes. |
| Decode | The package can replace the linked FFmpeg or PyroWave decoder with `video-decode/1`. The decoder preserves each access unit’s frame metadata through reordering. | The v1 package ABI delivers CPU planes. GPU surface leases would need a new contract. |
| Post-processing | Ordered `PostProcess` stages borrow one exclusive planar frame. Grayscale blends both chroma planes toward neutral without changing luma. A package `video-filter/1` runs after grayscale or the signed luma operation. Several can [stack](core-plugins.md#stack-an-operation) by mutual agreement. | GPU filters require negotiated formats and synchronization. |
| [FSR Frame Smoothing](judder-repair.md) | Optional Windows `video-repair/1` can space scheduled VRR slots at the observed source rate and retime early or late pictures from pre-HUD originals. | Requires the linked DXGI renderer and time before the expected deadline. Visual quality and total latency need playback qualification. |
| Render | The selected `video-render/1` provider receives the SDL window and final frame. The linked defaults are DXGI on Windows and SDL elsewhere. Renderer cleanup precedes window teardown. | Correlated display feedback depends on the linked presenter. A package renderer can report accepted or skipped submissions. |
| [Draw plugins](draw-plugins.md) | Any number of `video-draw/1` plugins add layers to the finished picture, before the HUD. One each can change, zoom or place the picture itself. `video-source/1` adds images. | DXGI only. SDL OpenGL and direct Vulkan need their own versions. HDR, 4K cost and Composition VRR need hardware checks. |
| Overlay | F3 bounded 100-sample CPU submission graph, drawn after processing. Heights are milliseconds (64 ms cap). Toggle does not change pace. | Rich diagnostics with correlated decoder, CPU, GPU and actual display observations. |
| VRR policy | Pure Qt `93c43e74` protected-rate and headroom arithmetic in `video/timing.rs`; diagnostic only | Port adaptive scheduling and replay against the same captured frame identities. Qualify swapchain feedback on HostPC. A rate recommendation, OS mode, CPU submit or successful SDL call is not evidence that VRR engaged. |

Only the trusted [application package](core-plugins.md) can supply native libraries.
The [signed, session-local luma module](plugins.md) is a data table interpreted by the viewer.
Keep native surface release on the owning thread. A future timing controller
must consume matched source/decode identities and bound its wait/queue. It
must not infer source cadence from requested FPS, treat a redraw as a new
source frame, or present CPU submission as measured display timing.

## Windows pacing with the linked DXGI renderer

DXGI now creates a session-local pacing provider (`native/pacing.cpp`). The
vendored timing core builds on Moonlight Qt `648c5bed` and imports GPU reserve
and scheduled frame recovery from `2604dc9c`. Tsuki retains its native
near-refresh scheduling and paired release policy. The optional size-checked
video-pacing/1 callbacks pass completed Vulkan decode and draw durations
separately from CPU readiness. Recurring service variation can protect
existing reserve near refresh. The scheduled Wayland PyroWave queue respects
a recent recoverable slot for contiguous originals, bounded by the 25 ms
age limit. Four consecutive GPU samples at or above the source period
restore ordinary admission. Older plugins keep one-period admission. The
sources, historical replay fixtures and the original license are under
`client/native/qt-vrr`. `scripts/test-qt-pacer.sh` builds the controller suite.
FFmpeg carries the input sequence and 90 kHz RTP timestamp via `opaque_ref`
onto its matching output, not whichever packet the receive loop last pushed.
Decoder output, deadline and CPU enqueue use the same QPC domain.

With V-Sync on, VRR normally uses timed Composition below display refresh
and guarded DXGI at the refresh ceiling. Matched DXGI frame statistics are
refresh references only; unknown or active scanout keeps guarded flips
synchronized. With V-Sync off and tearing supported, VRR keeps source-timed
pacing but uses immediate DXGI flips. Fixed refresh uses DXGI; **Frame pacing**
controls fixed-refresh scheduling while **Smooth VRR timing** independently
controls VRR source cadence smoothing. The inline timing options apply only
to eligible VRR sessions, which use Qt's production interval-feedback policy.
Scheduled Composition and direct DXGI keep separate release policies. Both
price adjacent handoffs against measured input readiness when RTP gaps vary.
Scheduled Composition also accounts for its submission lead, spreads recovery
from a late enqueue over subsequent frames and limits optional delay to the
space left before queue admission. The renderer still rejects stale deadlines
beyond 40 ms. Short intervals that run into the display floor stay in the score.

Run `scripts/test-vrr-buffer.sh` to check these changes against the
[offline timing tests and M6 simulations](../client/native/qt-vrr/tests/vrr/README.md).

The Qt controller is supplied by the package-owned [`core.vrr` plugin](core-plugins.md), loaded through `video-pacing/1`, not linked into DXGI.
First-packet and reassembly timestamps are translated from common-c's relative
clock to absolute QPC; decoder submission, downloaded planar output and display
feedback use that same domain. FFmpeg carries the whole timeline through
reordering; the synchronous Pyro provider retains it with its pending packet.
Missing observations are not substituted with presentation time. This adapts
the controller to M7's decoder and native presentation queue, not a port of
Qt's prepared-ahead worker, receive-deadline feedback or shared GPU surfaces.

Near the display limit, scheduled VRR spaces brief bursts using the last
accepted deadline and recent flip feedback even with **Smooth VRR timing** off.
This uses temporary recovery time within the queue budget. Sustained input
can still reach full refresh. With the setting off, host timestamps stay
unfiltered.

On deep Wayland Vulkan FIFO, Core VRR 1.9.1 applies **Smooth VRR timing**
to the final presentation interval. Both settings retain the packet jitter
filter. See [Adaptive playout on Wayland](presentation-timing.md#adaptive-playout-on-wayland).

For the ordinary scheduled VRR planner, **Smooth VRR timing** smooths the host's 90 kHz RTP timestamps
before mapping them to the client clock. Each new gap moves toward the
average of up to eight consecutive host gaps, including the current one.
The correction stops at the previous replayed gap and skips changes that
would move the two gaps farther apart.
Each pair contributes at most twice the selected tolerance to the sum of
differences. Beyond four times the tolerance, this contribution fades to
zero at eight times the tolerance. For example, at 0.50 ms a 33 ms gap
has no influence on a run of 16.7 ms gaps. Missing frames and source
discontinuities clear the history.

The tolerance caps both the shift of each timestamp and the adjustment
to each gap, including reversals. At 0.50 ms tolerance the first change
can use up to 0.4375 ms and later changes can use up to 0.50 ms.
The filter needs no future frames or extra standing buffer. Local readiness can limit
an advance without changing the host average. **Host pacing** still scores
the original timestamps.

`scripts/test-pacing-adapter.sh` compares host, deadline and simulated display
spacing with the same cadence scorer on a 100 FPS long/short replay. This
isolates smoothing from the client interval score and is not a hardware test.
The script also tests real B-picture reordering and compares
clean and impaired 22½-minute simulated sweeps without a controller reset.
For a separate **interactive** 54-second hardware sweep, run `demo-video
--pacing-sweep --stats --overlay --presentation=fullscreen,1,0
--vrr=1,8ms,9950,120,500,1` on a 120 Hz VRR-capable output. A separate
producer loops a synthetic 720p H.264 GOP at 119/116/100/90/70/90/100/116/119
FPS with small oscillations, clustered delivery jitter and 24 ms stalls; it
uses the bounded ingress queue, not a sleep on the renderer. Each leg checks
throughput, timed inputs, budget limits and actual independent-flip
cadence. The normal 10-second 4K60 demo and the live session are unaffected.

Windows timing observers and custom in-game HUDs: see the [presentation timing contracts](presentation-timing.md).

### Oscillation regression results (December 2026)

The clean and impaired replays use the same continuous source trajectory and a
10-second quality history. Clean stayed at 0 ms; all nine impaired legs added
0.625–6.375 ms of buffering and returned to 0 ms in the clean tail. This is a
deterministic simulation, not measured latency.

Historical HostPC results below use the previous input-goal policy.
The separate 54-second hardware run used the 120-second history, stats and graph
visible, with 5,521 decoded frames, 5,520 accepted presents, 5,512 independent
flip records, one no-free-buffer skip and zero ingress drops. Per-leg **observed
flip intervals** on the descending sweep, median / p95 in ms: 119 FPS
8.33 / 8.78; 116 FPS 8.33 / 10.12; 100 FPS 9.46 / 21.98; 90 FPS
10.79 / 23.09; 70 FPS 14.02 / 20.87. All four ascending legs also passed.
The applied buffer spanned 6.50–7.92 ms across this shorter run. It did not
eliminate every hitch. These are Windows feedback records for a local H.264
fixture, not an optical measurement or a paired game stream.
