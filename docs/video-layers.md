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
| Post-processing | Ordered `PostProcess` stages borrow one exclusive planar frame. Grayscale blends both chroma planes toward neutral without changing luma. A package `video-filter/1` runs after grayscale or the signed luma operation. Another one can run [behind it](core-plugins.md#support-another-plugin). | GPU filters require negotiated formats and synchronization. |
| [FSR Frame Smoothing](judder-repair.md) | Optional `video-repair/1` can space scheduled VRR slots at the observed source rate and retime early or late pictures from pre-HUD originals. | Requires a built-in DXGI, SDL OpenGL or PyroWave Vulkan renderer and time before the expected deadline. Visual quality and total latency need playback qualification. |
| Render | The selected `video-render/1` provider receives the SDL window and final frame. The linked defaults are DXGI on Windows and SDL or PyroWave Vulkan on Linux. Renderer cleanup precedes window teardown. | Correlated display feedback depends on the linked presenter. A package renderer can report accepted or skipped submissions. |
| [Draw plugins](draw-plugins.md) | Any number of `video-draw/1` plugins add layers to the finished picture, before the HUD. One each can change, zoom or place the picture itself. `video-source/1` adds images. | Match the plugin to DXGI, SDL OpenGL or PyroWave Vulkan. HDR, 4K cost and Composition VRR need hardware checks. |
| Overlay | F3 bounded 100-sample CPU submission graph, drawn after processing. Heights are milliseconds (64 ms cap). Toggle does not change pace. | Rich diagnostics with correlated decoder, CPU, GPU and actual display observations. |

Only the trusted [application package](core-plugins.md) can supply native libraries.
The [signed, session-local luma module](plugins.md) is a data table interpreted by the viewer.
Keep native surface release on the owning thread. A future timing controller
must consume matched source/decode identities and bound its wait/queue. It
must not infer source cadence from requested FPS, treat a redraw as a new
source frame, or present CPU submission as measured display timing.
