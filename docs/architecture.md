# Client architecture and source evidence

The current [GameStream transport selection](../sdk/runtime/stream-providers.md#choosing-a-gamestream-transport) uses the unchanged shared common-c revision `94c65fd`. The Qt gitlink below records the earlier comparison baseline.

## Source references

The paths below are relative to `~/sources`. Inspect a pinned file with `git -C <checkout> show <revision>:<path>`. These are local Git objects.

| Checkout and revision | Files examined and relevance |
| --- | --- |
| `vibeshine_2` · `7c64564293e68574763b2470efaf0cc1ac1dd45c` | `crates/vibeshine-core/src/config.rs` sets the advertised name to **Vibeshine 3.0**. `crates/vibeshine-core/src/tests.rs` asserts the hostname returned by serverinfo. `README.md`, `src/stream_layers.rs` and `tests/stream_layers.rs` connect the factory, bounded-worker and hook contracts to runtime behavior. `docs/network-lifecycle.md` covers authority, failure assessment, the wire lifecycle and pause versus Quit. `docs/plugin-interfaces.md` distinguishes per-operation hooks from isolated, signed providers. |
| `vibeshine_2/streaming_host_sdk` · `621f5a3439e4acb49236ef18c97a43bb106070c7` | This is the host's pinned submodule. `src/stream.rs`, `src/hooks.rs`, `src/stream/dmabuf.rs` and `src/lifecycle/contract.rs` specify provider ownership, ordered wrap/replace calls, surface lifetimes and failure/cleanup fixtures. `vibeshine_2/tests/architecture.rs` checks SDK dependency direction. |
| `amaterasu` · `4d6069f3febc9ff16d25b277e714b0668a240c72` | `docs/vibeshine-source-map.md` maps the older C++ host. The 3.0 host's README attributes its network decision design to Amaterasu, and its lifecycle document explicitly attributes selected H.264, FEC, encryption and ENet implementation to this revision. Use the 3.0 checkout and SDK for current hooks. |
| `moonlight-qt` · `aba1c92c66fe5b68c9686b502c855d104e5c0263` | Local cached master used as the client baseline. The working checkout pointed at `89a953e2cffc0fb989b2f8439cf202e723743a4a`. `app/cli/commandlineparser.cpp`, `app/cli/startstream.cpp`, `app/backend/nvpairingmanager.cpp` and `app/backend/nvhttp.cpp` show the operator path, pairing challenge, server certificate, app list and launch. `app/streaming/session.cpp` owns the native connection and orders stop. `app/streaming/video/ffmpeg.cpp` submits coded units and receives decoded frames. |
| Same Qt revision | `architecture.md` separates negotiated settings, pacing, actual presentation feedback and PyroWave. `tests/vrr/README.md` explains the deterministic replay limits, and `tests/vrr/tst_waylandfeedback.cpp` uses a private test compositor. `tests/pyrowave/README.md` distinguishes wire/fixture checks from GPU round trips. |
| `moonlight-qt/moonlight-common-c/moonlight-common-c` · `f0de13cb6e6b7ac5b81c91ad4f9107398e86a024` | Gitlink at the selected Qt baseline. Inspect the object explicitly since the current working submodule points elsewhere. `src/Limelight.h` defines Annex B submit, IDR recovery, callback lifetimes and asynchronous startup interruption. `src/VideoDepacketizer.c` and `src/RtpVideoQueue.c` locate packet repair/assembly upstream of decode. `tests/test_video_merge.c` and `tests/test_legacy_start_abi.c` give regression entry points. |

## What changes on the receiving side

| 3.0 behavior | Tsuki design | Probe through its interface |
| --- | --- | --- |
| Session-scoped factories open and release a provider on its owner thread | Open one selected decoder per negotiated format and one presenter per window. Keep display objects on the event-loop thread. Session owns worker cancellation and joins. | Substitute a decoder fixture that fails during open, then verify every acquired handle releases once. |
| Ordered outer-to-inner hooks take an owned value, forward once, transform or supply a result | Start with the compiled Rust presentation hook exercised by the seed. Add decode, input and audio hooks when a consumer can name the operation, result and owner. A full provider replacement owns its own initialization and cleanup. | Compose two hooks, preserve order/error, skip downstream explicitly and reject double forwarding at compile time. |
| Capture moves an owned CPU frame or native surface to encode | Transport yields complete encoded access units. A decoder consumes a unit and may emit zero or several frames. A presenter accepts or skips a decoded frame. Later GPU leases carry layout and synchronization through the last display read. | Feed an independently produced short clip, assert expected marker pixels/order and that buffers release after presentation. |
| Bounded work, receipts, overload behavior and scoped cleanup | Cap the encoded queue by item count and bytes, cap individual units and bound decoded frame leases. On a broken reference chain discard until recovery, request an IDR and honor the negotiated limits. Drop a stale decoded frame only after releasing its lease. Input releases need ordered retry. | Stall each consumer. Track max items/bytes and drops, resume at a known random-access frame, cancel while full. |
| Providers report outcomes. Trusted code verifies before admission, fallback or termination. Signed workers receive narrow grants. | Session checks the paired identity, allowed route, negotiated codec and source approval. Hooks receive just their operation's payload. Report errors with stage and cause. A best-effort, bounded observer receives timing metadata and cannot authorize, stop or redirect the session. | Spoof a successful observer report and exercise a mismatched pin. Both paths must leave launch unavailable until identity passes. |
| Host supplies display leasing, capture, encoding, application launch/injection and host-admin plugins | The client selects an advertised application, receives/decodes media, presents locally and later captures local input for transmission. The host retains its own capture/display, app and input-device lifetimes. | Verify a client disconnect releases the viewer while leaving an existing remote application intact. |

## Data flow

```text
operator → session owner → paired host control → app selection and launch
                                ↓ negotiated session + authorized route
                    media transport → access units → decoder → presenter → Linux window
                                                                      ↓
                                                               display feedback
```

Pairing state survives a session. The control adapter owns access to credentials and persists the approved pairing atomically after verification. Transport owns protocol callbacks, reassembly and repair. It passes a complete unit with codec/configuration, frame identity and source timestamp, plus local monotonic arrival time. The decoder owns codec state. The presenter owns window feedback and release of accepted frames. Preserve source time, local arrival, decode completion, submit and display feedback as separate observations. A missing display timestamp stays unknown.

Keep one session and one validated static profile for the first release slice. Open the decoder after negotiation, use one fixed-refresh window, and cap in-flight work. Record initial queue limits from the profile and exercise their overload paths before live use. An internally owned media callback can call the bounded ingress directly. A C-owned unit must be consumed during its lease or copied into a bounded allocation before return.

Resource cleanup follows the selected adapter. In the pinned common-c header, start and stop are non-thread-safe. Interrupting startup returns before the start call necessarily finishes. The Qt pull-based decoder must be destroyed on its owning thread before the final transport stop. For a push adapter, close frame intake, tolerate in-flight submits until cleanup, and retain callback context until callbacks quiesce. Serialize a new start behind completion of the previous one. Verify each selected mode's release order with a late callback and partial-start failure.

## Provenance

The Qt root `LICENSE` and common-c `LICENSE.txt` at the revisions above contain the GNU GPL v3 text. The 3.0 host and SDK trees had no top-level LICENSE or COPYING file at the inspected revisions. The private Linux build links the pinned common-c transport and system FFmpeg/SDL2. [Decision 0002](decisions/0002-linux-video-slice.md) records the native inputs and local qualification boundary. See [Tsuki’s license](../LICENSE.md) for the current application terms. Review the licenses of the components shipped in each build before distribution.

The opt-in `--audio` path keeps native packet admission and the SDL sink out of the video loop. Rust owns a bounded FIFO, one supervised child and bounded shutdown. The child owns Opus and SDL because a native backend can abort when the audio server goes away. Decision 0003

See [receiving-side plugin layers](video-layers.md) for the implemented Windows renderer path and remaining parity gates.

## Packaged core plugins

The [package provider contracts](core-plugins.md) cover the Qt scene, Windows pacing, decoder, renderer, video filter, desktop mapper, controller source and audio output. The SDK’s [package resolver](../sdk/plugins/src/plugins/packaged.rs) selects bindings for inventory and playback. The [plugin manager](../sdk/plugins/src/native.rs) validates C tables and owns module lifetimes. The [player adapter](../sdk/runtime/src/plugins/native.rs) connects them to the streaming pipeline. [Video providers](../sdk/runtime/src/video/providers.rs) compose the video path. The session owner keeps authorization, transport, queueing, cancellation and release order. Audio devices open in a child process.

Plugins own their settings declarations. The [SDK settings code](../sdk/plugins/src/plugins/settings.rs) validates them. The backend reads effective values at provider startup and publishes [versioned pages](plugin-protocol.md#portable-plugin-settings). The stock scene, embedded host editor and [independent Python frontend](../sdk/client/examples/providers/settings.py) all consume the same edit snapshots. Only the companion writes preferences. A launcher replacement cannot turn a repository entry into executable code through this contract.

## Managed external plugins

[Tsuki](../client/src/main.rs) passes its application identity and version to [`streaming-client-runtime`](../sdk/runtime/src/application.rs). The runtime creates a [`streaming-client-plugins` manager](../sdk/plugins/src/lib.rs) with Tsuki’s storage paths and the player’s compiled providers. An [existing player](../sdk/examples/plugin-only/README.md) can create its own manager and keep its streaming code.

The launcher displays metadata, collects edits and owns navigation. A short-lived backend command applies each change through the manager. The QProcess bridge consumes [structured snapshots and events](plugin-protocol.md). The [management modules](../sdk/plugins/src/plugins) have the following responsibilities.

- `manifest`: versioned catalog entries, schema validation, configuration bindings, compatibility and capability conflicts. The compiled provider descriptions stay beside the provider implementations.
- `repository`: HTTPS transport, bounded signed catalog admission, source trust and rotation, cached receipt validation. The offline official collection has a separate compile-time trust anchor.
- `store`: atomic local transactions, version/configuration selection, installation receipts and artifact admission. Portable and per-user placement comes from `storage`, not the frontend.
- `protocol`: UI-facing snapshots and operations. Read-only inventory and stream startup never initiate synchronization.

The [SDK](../sdk/plugins/src/plugins.rs) binds verified plugin data to supported operations. Stream startup acquires one validated local snapshot, detects slot conflicts and hands immutable operation data to the existing decode/input hooks. Updating an installation cannot change an already running operation. Registering a repository does **not** register code in the process. Adding a new capability requires a reviewed host implementation and binding; adding a catalog entry for a supported capability requires no launcher change. See [plugin behavior and security](plugins.md).
