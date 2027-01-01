# 0008 · Core plugin isolation

On Linux and Windows each Tsuki backend session starts a multithreaded Streaming SDK **User** worker on demand. All stock core roles share that process and its empty grant set. The client retains the OS services. Separate backend invocations, including a launcher layout query, have independent lifetimes.

## What runs where

[The backend](../../sdk/runtime/src/plugins/sdk_worker/shared.rs) starts one embedded executable through `streaming-sandbox`. Each channel binds to a host-selected role and keeps its own instance state. Video and audio run on independent threads. The disposable audio device process receives checked PCM from the session.

Callers exchange frames directly with the worker. The client checks the request ID, stream and size bound before accepting a reply. The 32-call limit applies across the whole worker. A single deadline covers queueing, partial writes and partial replies.

* Linux uses nonblocking host pipes. The worker runs video on its input thread and sends audio and control requests to separate ordered queues. Replies can arrive out of order.
* Windows starts with two private duplex pipes. One worker thread handles video and control. The other handles audio. Before opening any roles the client negotiates [shared memory](../../sdk/runtime/src/plugins/sdk_worker/shared/mail.rs) over the first pipe. The client verifies that the reported process owns the original inherited pipe by comparing kernel objects. It sends only worker-local handles for two anonymous mappings and their events. Each worker thread can wait for requests and signal its replies. The worker receives no process handle or additional SDK grants.
* Each Windows mapping holds one frame up to the existing 4 MiB payload limit plus framing. Each direction has a ready flag and an auto-reset event. The sender signals the event only when the receiver registered a wait. The receiver copies bounded bytes into private storage before interpreting them. After an idle interval the first three waits block immediately if needed. Once three consecutive gaps between wait starts are each below 100 µs, the receiver polls for up to 12 µs or 128 iterations before blocking. A gap of 100 µs or more resets the count. During an overlapping upload another caller can collect the pending reply by ID before submitting its own request. If shared memory setup is unavailable, both threads keep their original pipes. After startup a failed exchange retires the worker without replaying a request.

VRR queues up to 1 KiB of ordered notifications and sends them with the next worker query, on overflow or at teardown. Each plan includes the timed slot and whether a successful submission can open a recovery window. The client queries the current queue horizon only during possible recovery. A reply that processes a commit includes the interval sampled at that commit. Wayland asks for it immediately only when feedback needs it before the next query.

On Windows, the [DXGI presenter](../../sdk/modules/client/dxgi_planning.h) can request FSR repair and VRR scheduling in one exchange for 10-bit GPU conversion once the current textures are ready. CPU conversion keeps the two calls separate because batching increased total frame preparation time in 8-bit tests. The worker requires two distinct, already open stock roles on the same video thread. It preserves the separate timestamps taken before and after drawing. The host still checks the repair decision and the deadline independently. It never retries a stateful plan after losing a reply.

Without repair, the presenter can draw 10-bit planes while the worker schedules the frame. It can upload the picture or use planes already populated by the decoder. Drawing stays on the presenter thread and starts after the request has been written. The caller releases the transport lock and lets other callers use the lane during the draw. CPU conversion, colour changes and diagnostic upload checks keep their original order.

Adaptive HUD snapshots include effective delay, score and repaint statistics. Changes to policy state invalidate the cached HUD values. A counters-only query skips formatting the HUD text. The submit graph gets its scale from the renderer once and keeps the latest 100 bars in the client.

DXGI timing queries include capture statistics. A HUD refresh can also request the graph in that exchange. Only an explicit graph request replaces the picture that the HUD thread can draw.

Decisions that the presenter needs immediately still block for a reply. A rejected call closes that channel. Losing the process or reaching a transport timeout affects all core roles. Threads share memory, so only compiled stock roles may enter this process.

| Role | Worker input and output | Stays in the client |
| --- | --- | --- |
| Launcher UI | Navigation order and window rules | Compiled Qt scene, preferences, library and UI actions |
| GameStream host | Command, argument count and anonymous selection flags | Pairing, profiles, app data, TLS and sockets |
| GameStream session and common-c | Numeric stream capabilities, codec, audio mapping and transport plans | Launch tickets, protocol I/O and common-c connections |
| Multiseat | Relevant advertised features and seat decisions | Host identity and authorized launch actions |
| Decoder | Backend ordering and packet map validation | Encoded pictures, FFmpeg and hardware decoding |
| SDL and DXGI renderers | Presentation capabilities, mode and per-frame plans | Windows, surfaces, textures, Vulkan, OpenGL and D3D calls |
| Grayscale | Strength to chroma lookup tables | Applying the tables to pixels |
| VRR | Timing observations, pacing decisions and graph commands | Clock, waits, display feedback and drawing |
| FSR Frame Smoothing | Frame timing, repair decisions, deadlines and interpolation phase | Texture history, fixed shaders, GPU submission and presentation |
| Desktop, SDL gamepad and XInput | Device classes or available slots and mapping tables | Raw input, local shortcuts, device handles and feedback |
| Opus and stereo audio | Channel map, compressed packets and decoded PCM including loss concealment | Audio devices, playback queues and feedback |

The client validates replies before using them. The [callback policy](../../sdk/runtime/src/plugins/authority.rs) uses the SDK mediator separately to restrict command-specific host callbacks. An interface that lets a trusted broker use a window or device does not give a worker a pointer or a GPU grant. Declarative client protocol extensions and signed catalog data contain no executable worker.

## Third-party core plugins

Keep **Sandbox core plugins** enabled. The package supplies the binding and matching artifact in `core-plugins/`. The client snapshots the selected library and starts a separate SDK User worker with no extra grants. Matching overlay roles in one media library can share state. An effect plan always has a separate channel and process, including when another binding names the same artifact. The client checks role identity and the size and contents of replies before use.

| Contract | What the worker receives |
| --- | --- |
| `video-pacing/1` | A selected base policy and timing records. Up to three optional adjustment wrappers compute bounded delays in private workers before playback. |
| `host-provider/1`, `session-provider/1` | Selected host command or private handoff, negotiated media and bounded stream I/O. No direct sockets. An embedding application can [approve one connection](../../sdk/runtime/stream-providers.md#one-approved-connection) for one selected role and operation. |
| Packet `video-decode/1`, `video-render/1` | Coded units and checked software planar buffers. Renderers may fill a [windowless RGBA target](../../sdk/client/examples/render/README.md) or use a private software SDL window where available. Only the viewer updates the display. |
| [Policy-only `video-decode/1`](../../sdk/client/examples/decoder/README.md) | An approved set of decoder classes and settings at startup. The viewer owns the device, compressed packets, decoded output and permitted fallback. No per-frame policy exchange. |
| `video-source/1`, `video-repair/1` | Coalesced software source snapshots, or timing and interpolation metadata for host-owned FSR passes. |
| `video-filter/1` and legacy `video-draw/1` | Frame data, timing and bounded pixel buffers. Drawing defaults to Mesa software OpenGL or D3D11 WARP. A selected library can use a private hardware context and dedicated shared textures for a [single-picture effect](../draw-plugins.md). The client owns the presenter. |
| [Plan-only `video-draw/1`](../draw-plugins.md#effects) | Open settings and approved edits in a private worker. The client validates the sampling mode, deband threshold and dither amplitude and runs a fixed program on its own graphics device. No per-frame exchange. |
| `controller-source/1` and `desktop-input/1` | Virtual controllers and focused input events. The client routes feedback to the matching device. |
| `session-hooks/1` | Per-declaration stream observations, preparation, negotiated messages and checked route or viewer proposals with results. A [dedicated control hook](../../sdk/runtime/sandbox-providers.md#a-dedicated-control-hook) receives only the reviewed message port. |
| `audio-output/1`, `data-output/1` | Audio samples and a client-owned playback interface, or typed fragments and descriptors. Optional audio clock, buffer metrics and bounded local feedback. |
| `launcher-ui/1` | A [separate Qt scene](../../ui/windows/README.md) with display and navigation messages. The trusted window retains pairing and launch approval. |

The declarative `client-protocol/1` binding still requests data without loading code. Use a matching binding suffix for the selected session hook. Isolation excludes cross-package function pointers, shared process memory, arbitrary helper libraries and direct access to host devices. The SDK supports [bounded continuations and metadata imports](../../sdk/runtime/sandbox-providers.md#cooperation-and-timing). Approved live settings require an explicit provider callback. Other edits take effect on next use. Effects that copy full pictures between processes can reduce playback speed.

## Runtime and packaging

* Linux needs `/usr/bin/python3`, `/usr/bin/bwrap`, libseccomp and a working namespace setup. Check that an outer container allows SDK workers. Windows uses the SDK's AppContainer runtime. On a noninteractive window station the client selects an embedded headless media dispatcher for pure callbacks. Device, window and USER32-dependent modules may be unavailable.
* Cargo embeds the worker with Opus and both GPU timing policies. The release build strips symbols from this executable to reduce the bytes the SDK stages and verifies at startup. Install the selected VRR and FSR CMake targets with their JSON bindings and native libraries. The standalone worker targets are Linux test fixtures.
* On Linux and Windows a missing worker, failed handshake or invalid response never authorizes native execution. A required operation fails. An optional effect can be skipped. If the launcher cannot use its worker, a built-in recovery window still offers the Diagnostics setting.
* To run trusted package plugins natively, clear **Settings → Diagnostics → Sandbox core plugins** and restart the launcher. This gives package code full client access. The launcher applies its saved choice to its children. For a direct backend invocation only, set `STREAMING_CORE_SANDBOX=off`. Old sandbox preferences and `STREAMING_PLUGIN_SANDBOX` do not select native mode.
* A contract without an isolation adapter remains unavailable in sandbox mode. Keep the package writable only by trusted users. The native setting never disables isolation for unsigned local filters.

## Local filters

Windows accepts a 64-bit PE console executable for the current architecture. A DLL, a device path, an alternate stream or a file reached through a reparse point is ineligible. The player launches the stored executable in a separate AppContainer and connects its standard streams to one private duplex pipe. Use binary mode for both streams. Include all non-system dependencies in the executable. See the [executable wire check](../../sdk/runtime/tests/test-local-worker.py).

Each enabled executable filter package has its own SDK User process. The client rechecks the installation identity, binding and bytes before starting it. Identical publishers, binaries or permissions never merge approvals. Core diagnostics, legacy guest and GPU settings give these executables no extra access. The existing managed filter slot accepts one active filter at a time.

For an SDK filter, pair `name.worker` with a matching JSON binding using `video-filter-worker/1` and the same ID and settings schema as a library. On stdin read a little-endian u32 length followed by JSON with `contract`, installation `id`, `settings`, `width`, `height`, `fps`, `format`, `hdr` and frame size `bytes`. Reply on stdout with the eight bytes `STFILT01`. For each 56-byte [frame metadata record](../../sdk/client/include/frame_timing.h) followed by a frame of the specified byte length, return a frame of that same length and flush. EOF closes the session.

Each locally installed legacy `video-filter/1` runs in its own Linux process on x86-64 or AArch64. This separate path requires Landlock ABI 3 or newer. The client sends a sealed library snapshot, effective settings and host-sized frame buffers. The filter has access to runtime libraries and the loader cache, with no writable host directory, paired profile or new sockets.

Admission accepts a JSON binding up to 64 KiB and an ELF or PE image up to 3 MiB. The existing 8 MiB store limit still applies. The local namespace separates the installation ID from the library's ABI ID. The digest detects mismatched bytes and does not authenticate a publisher. Startup checks the binding and digest again. Constructors and ABI lookup run inside the worker after filesystem, resource and [seccomp](https://docs.kernel.org/userspace-api/seccomp_filter.html) restrictions. A rejected startup never retries with more access.

On Linux the client sends metadata and pixels together with a vectored write. For larger frames it requests a larger socket send buffer in both directions, capped at 512 KiB per request to the kernel. The protocol still handles short transfers and smaller system limits. Only complete replies replace a frame. Startup has four seconds and each frame has 250 ms for the full request and response. A failed frame closes the worker, issues a warning and lets the original picture continue. These are failure limits. Copying full frames across processes has a performance cost. Both paths support synchronous CPU filters. The legacy loader also restricts thread creation.

For legacy libraries only, the optional guest mode maps the current user and group to ID 0 in a [user namespace](https://man7.org/linux/man-pages/man7/user_namespaces.7.html). The launcher retains a namespace descriptor and only the filter worker joins it. The device grant is independent of guest mode. For CLI testing use `STREAMING_PLUGIN_GUEST_ADMIN=on` and `STREAMING_PLUGIN_GPU=0000:00:02.0` with the actual PCI address from the machine. The worker checks the PCI identity, device type and DRM minor before granting one [render node](https://docs.kernel.org/gpu/drm-uapi.html#render-nodes). This exposes the selected device's driver interface. Vendor-specific device nodes, hardware encoding and host administrator operations are outside this initial implementation.

## Validation

On either platform, the optional release benchmarks compare native calls with one shared SDK User worker. `benchmark_core_handoffs` first sends one small decoder query per 120 Hz wakeup with no concurrent audio. It then sends three identical queries per wakeup and finally runs continuously. Compare the first call with the following two to see how much the idle interval costs. `benchmark_core_round_trips` runs Opus and video concurrently. Both check every reply and print median, p95 and p99 times excluding startup, rendering and device I/O. Run them on an otherwise idle machine.

```sh
cargo test --manifest-path sdk/runtime/Cargo.toml --release --locked --offline --lib benchmark_core_ -- --ignored --nocapture --test-threads=1
```

Run from the checkout with the backend built and the CMake plugins installed in the example prefix. Omit `--core-plugins` to skip positive checks for the native GPU libraries. Omit optional flags on systems without Qt, unprivileged namespaces or a suitable GPU. The GPU check needs libdrm headers. The fixture builds its own libraries and uses a disposable portable package.

```sh
cargo test --manifest-path sdk/runtime/Cargo.toml --locked --offline --lib worker_matches_native -- --ignored --test-threads=1
mkdir -p target/sandbox-bridge
(cd target/sandbox-bridge && qmake6 ../../ui/windows/tests/sandbox.pro && make)
python3 scripts/test-plugin-sandbox.py target/debug/tsuki \
  --qt target/sandbox-bridge/test-sandbox --guest --gpu 0000:00:02.0 --core-plugins target/package/core-plugins
```
