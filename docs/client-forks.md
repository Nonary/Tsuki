# Client fork features and the Tsuki SDK

The original review of **76 implementation cases from 29 client and library repositories** found 25 that fit the existing contracts, 38 that needed SDK extensions and 13 that needed platform or engine work. The [updated SDK audit](sdk-extensions.md#case-map) identifies a public package path for each of the 38 extension cases. The [verification notes](sdk-extensions.md#evidence-and-limits) separate executable checks from simulated playback and device callbacks. The verdicts and descriptions below record the original gaps. Feature behavior stays in plugins.

**Start with the feature, then identify the first decision a provider cannot make.** If it already gets the inputs and can produce the result, ship the provider. If two cases look identical through the SDK but need different outcomes, expose only the missing fact. If the client owns the effect, let it call the provider for a proposal and return the actual outcome. The provider owns its wire names, policy, state, counters, history and UI.

For example, a virtual display toggle needs **no SDK change**. The [example package](../sdk/client/examples/providers/core.client-protocol.example.json) already sends an optional choice when two fresh capabilities permit it. A picker populated from the host needs a paired read and a way to bind one choice to this launch. Neither case needs a display manager in the client SDK.

[Extension points](#extension-points-by-operation) · [Library and launch](#library-and-launch) · [Pairing and sessions](#pairing-and-sessions) · [Paired services](#paired-services) · [Stream negotiation and feedback](#stream-negotiation-and-feedback) · [Picture and sound](#picture-and-sound) · [Input](#input) · [Extension tests](#extension-tests) · [Evidence](#evidence)

## How to read the catalog

| Verdict | Can an independent author implement the behavior described? |
| --- | --- |
| **Fits** | Yes, on the stated path. Reuse an existing operation, package a replacement or call an existing client service. A compatible peer or device may still be required. |
| **Extend** | The client owned the operation or resource. A provider needed a fact, callback or permitted result. See the [new contracts](sdk-extensions.md). |
| **Engine** | A hook alone cannot deliver this. A session, transport, platform or device implementation is needed first. The row identifies its owner. |

Replacing a decoder and keeping the installed decoder are different requirements. The [package slots](core-plugins.md) are selected by the distributor. A [signed repository](plugins.md) can supply a luma table or a face-button permutation on Linux and Windows. Internal Rust traits and linked device callbacks do not by themselves give an external package that capability.

<a name="six-generic-hooks"></a>

## Extension points by operation

**Extend the operation that already owns the work.** Follow Vibeshine 3's approach. Use declarations for data, a service for a resource the client already manages and a typed callback when a provider has a decision to make. Keep [session control and rollback](decisions/0001-session-and-hooks.md) with Moonlight.

For example, Vibeshine's Workshop provider declares HTTP routes, negotiated messages and scheduled calls through the same `Route` type. The provider keeps its own per-connection measurements and decides when to propose an FEC change. Its Notes provider binds two routes to an existing desktop text service. Media code uses typed hooks on the provider thread. See the [SDK sources](#evidence).

For Moonlight, that gives three practical choices.

* **Extend a declaration.** Two plugins that interpret the same host flag differently can share the [library snapshot](../sdk/client/qt/library.h). Let each declare which public fields it needs and interpret them in its own scene.
* **Reuse a service.** A monitor picker and a session browser can declare different reads on the same [paired client](../sdk/runtime/src/control.rs). Share operation names, bounds and grants with negotiated control routes where useful. Keep HTTP replies and live message delivery with their respective transports.
* **Extend a typed operation.** An eight-transition chord only needs more room in the [existing report batch](../sdk/runtime/src/desktop/provider.rs). A delayed release needs a focused wake on the same mapper. Both reuse the existing report validation. Neither requires a new plugin slot.

**31 cases use one group. Seven combine groups.** The labels describe what providers need. The number of SDK interfaces can vary independently. For example, observing host metadata and observing encoded video belong to different operations even though both are read-only.

| Group | Used by | Smallest change at the point of use | What Moonlight owns |
| --- | ---: | --- | --- |
| **Observe** | 9 | Deliver selected public response fields, a sample or a read-only view of a media unit. Identify the source, sequence and clock when relevant. Bound asynchronous copies and signal gaps. | Reading a fact cannot change an operation. Permission to see timing conveys no access to video bytes. |
| **Bind** | 7 | Before an existing request or negotiation, accept a declared value, constraint or reference to a freshly verified selection. Return the effective value, omission or refusal. | The [validator](../sdk/plugins/src/plugins/client_protocol.rs) reserves core fields. The [paired client](../sdk/runtime/src/control.rs) checks identities and decides whether to send. A binding cannot start a request. |
| **Request** | 13 | On an authorized action or poll, accept one declared peer operation with bounded parameters or a chunk. Return a correlated result, conflict, refusal or cancellation. | The [paired client](../sdk/runtime/src/control.rs) selects the PC and authenticates. Grant reads and writes separately. This works before a stream exists. |
| **Message** | 6 | Deliver an admitted incoming message or solicit an outgoing one on a route reserved for this connection. Check offer, direction, message ID, size, ordering and delivery mode. | The [transport](../sdk/runtime/native/transport.c) owns reservations, queues and reconnect. Incoming traffic can be unsolicited. Queuing a send proves no peer action. |
| **Present** | 4 | At a presentation opportunity, accept a viewport, layer or extra image for an offered slot. Lend only the permitted resources and report the effective transform or submission result. | The [presenter](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/repair_provider.h) owns resource lifetime, capacity, deadlines and submission. Drawing a layer grants no input capture. |
| **Input** | 9 | At a focused event, device poll or feedback delivery, admit a typed batch of reports, device capabilities or expiring output for the selected device. | [Capture](../sdk/runtime/src/desktop/provider.rs) and the [device owner](../sdk/runtime/src/input.rs) arbitrate focus, validate the entire batch, track held state and stop outputs on reset. |

The counts overlap. **Request, Input and Observe together cover 24 of 38 cases** if every listed operation in those groups is available. The count measures feature coverage. It says little about implementation effort.

### Cases in one group

| Group | Cases | Features grouped by the new access they need |
| --- | ---: | --- |
| Observe | 5 | [Display fallback explanation][require], [permission and capability masks][permission], [launch warnings][warning], [recording alongside the stock decoder][mux], [played audio clock][clock] |
| Bind | 4 | [Verified app UUID][uuid], [measured refresh hint][fraction], [specific run on resume][instance], [decoder level limit][level] |
| Request | 11 | [Prepare and release][prepare], [handoff or suspend][move], [browse or add games][native], [session and host diagnostics][sessions], [profile sync][sync], [clipboard sync][clip], [file transfer][upload], [virtual mode change][resolution], [reversible trial][doctor], [host recording outside the stream][dvr], [manual live bitrate][live] |
| Message | 2 | [Presentation phase feedback from an existing pacing provider][phase], [party mixer controls][party] |
| Present | 2 | [Additional generated frames][generate], [pan and zoom][zoom] with the effective viewport applied by the existing pointer mapper |
| Input | 7 | [Timed drag and sensor polling][drag], [longer key chords][chord], [native contacts and pen][pen], [pad touch, motion and battery][motion], [rumble and waveform routing][rumble], [audio-driven vibration][bass], [controller attributes and haptics][steam] |

### Cases combining groups

| Case | Groups | What crosses the boundary |
| --- | --- | --- |
| [Monitor picker][monitors] | Request + Bind | Read choices from this PC. Supply one validated choice to this launch without changing defaults. |
| [Adaptive bitrate negotiation and reports][abr-offer] | Bind + Observe + Message | Answer an offered feature bit, sample arrivals and decoder health, then exchange reports and status. |
| [Live adaptation over a paired service][adapt] | Observe + Request | Deliver measurements. The provider decides when to request a change and interprets the reply for that stream. |
| [Negotiated FEC summaries][offer] | Bind + Observe + Message | Answer the offer, deliver completed and abandoned block outcomes, then let the provider encode and schedule reports. |
| [Advertised command menu][commands] | Observe + Message | Deliver the ordered public list. Send only an authorized selection against the current list. |
| [Remote cursor][cursor] | Message + Present + Input | Receive shape and ownership updates, draw the provider's cached shape and arbitrate capture and motion. |
| [In-view shortcuts and virtual buttons][menu] | Present + Input | Draw a layer, route focused hits and validate the resulting local action or input reports. |

Count the minimum for the path in each row. Inputs used only during a decision, such as the qualified refresh rate at launch, travel with that call. Its result goes back to the caller without a separate observation grant. **Message** checks a peer offer itself. Add **Bind** only if the provider must also contribute to the negotiation. For in-stream recording controls use **Message** in place of **Request** when the peer requires it.

Reuse existing access. Pacing feedback and audio samples remain available to their current providers. The [pinned transport](../sdk/runtime/build.rs) already supports [Steam Controller feedback][steam-feedback] and [attribute reports][steam-attributes], so the missing work there is routing them to the device provider.

### Shared rules

* **Schedule through the owner.** Use a declared interval for periodic reports or a requested wake for a delayed release. The plugin decides which slider updates to combine. The owner cancels pending wakes on reset.
* **Scope work to its owner.** Match replies to the provider, PC, invocation and stream or device generation where applicable. On successful preparation, register one bounded release attempt on cancellation, startup failure or normal close. A late successful preparation still needs cleanup. The peer owns expiry if it cannot be reached.
* **Compose only explicit grants.** An observer stores measurements privately. A later control callback can ask that same provider for an action. A cross-process result, such as vibration from the audio worker, must pass through a bounded typed handoff to its owner. Never run peer I/O on a frame or input callback.
* **Preserve compatibility.** Keep data bindings declarative and native callbacks optional and size-checked. The package supplies field names, message layouts, policy, history and UI. Preserve current behavior when absent. Reject an unmet required guard. The SDK still needs underlying support for platform events, additional player slots or peer features.

## Library and launch

The [launcher bridge](../sdk/client/qt/client.h) supplies [library snapshots](../sdk/client/qt/library.h) and supported commands. [Client protocol](client-protocol.md) is one package-selected **data** binding. It reads shared settings once per invocation. It cannot execute a policy callback. A custom scene can keep private state and pass supported stream options without editing the stock scene.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [Game shelf in the Moonlight Qt VRR fork][shelf] and [Nightjar ordering][order] | Fits | Use `launcher-ui/1`, covers, app IDs and recents. Keep sort keys, favorites, local history, themes and controller navigation in the scene. Scope app IDs by library identity. |
| [Nova refresh and backoff][refresh] | Fits | Schedule `refresh-library` while idle and diff snapshots in the scene. One bridge child runs at a time. This covers refresh of the standard library. |
| [Athena store ID and shortcut flag][athena] and [Pyrolight multiple sources][sources] | Fits | Declare `app_fields`, preserve repeated strings and leading zeroes, then group or badge in the scene. Keep the normal launch ID. |
| [alantian Qt cover invalidation][art] | Fits | Bind `artwork_revision`. Let the existing [cache](../sdk/client/qt/artwork.h) discard late downloads. The provider chooses the revision field. |
| [VipleStream VR catalog][vr] and [Eclipse co-op pane][coop] | Fits | An optional `applist` query selects rows at browse and launch preflight. Project tags such as VR kind with `app_fields`. A tile says nothing about stereo rendering or concurrent streams. |
| [Nightjar game presets][profiles] | Fits | Choose supported codec, mode, pacing and bitrate arguments per app before `stream`. Keep inheritance and formulas in the scene. Respect [codec bounds](../sdk/runtime/src/session.rs). |
| [Artemis display request][display], [Athena buffering hint][hints] and [Android 3D gamma preference][gamma] | Fits | Bind optional boolean, integer or token settings to `launch` and separately to `resume` where applicable. Use `requires` for positive boolean fields. Omit “auto” and preserve an explicit zero. |
| [alantian Qt “always” display mode][require] | Extend | The fork warns and falls back when the driver is missing. Omission already fits. Expose the fresh public driver and HDR flags or a skipped-field result so the provider can explain the fallback. |
| [Artemis permission mask][permission] and [Eclipse capability bits][bits] | Extend | Project only declared public fields from authenticated server info to the active UI. The provider interprets versions and masks. The peer enforces permissions again. |
| [Vibelight monitor enumeration][monitors] and [selection][monitor] | Extend | A fixed token can already be sent. For a dynamic list, add a paired read and a validated per-invocation value for a declared field. Bind it to this PC and request. Never rewrite global defaults to convey one choice. |
| [Artemis app UUID alongside numeric ID][uuid] | Extend | Display the UUID via `app_fields` today. To also send it, let the client copy a single verified value from the freshly matched app into a supported identity field. Reject ambiguity. The [validator](../sdk/plugins/src/plugins/client_protocol.rs) reserves `appuuid`. |
| [Eclipse fractional display hints][fraction] and [MoreOrLessSoftware measured refresh][rate] | Extend | Literal integers fit. To follow the actual output, expose its qualified rate and precision at request time, or accept an invocation value when the launcher already knows it. Let the provider convert units. |
| [Eclipse fractional mode itself][mode] | Engine | Tsuki owns integer FPS in [mode validation](../sdk/runtime/src/video/mode.rs) and [launch](../sdk/runtime/src/control.rs). Carry a precise rate through mode validation and serialization if necessary. A second `mode` field would be ambiguous. |
| [Successful launch with a warning][warning] | Extend | Project selected, bounded plain-text response fields after normal launch or resume validation. Use the existing launcher event path. Drop an invalid optional warning without losing a good stream. |

## Pairing and sessions

The [session owner](decisions/0001-session-and-hooks.md) chooses the paired endpoint, validates app membership, admits media and owns cancellation and teardown. Give optional work a lifetime inside this sequence. A plugin must never have to call “continue” to let cleanup run.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [Nightjar QR entry][qr] limited to adding an address | Fits | A launcher with its own scanner can submit a candidate endpoint and use normal pairing. Scanning establishes no trust. |
| [Nightjar guest invitation and tunnel][invite] | Engine | The pairing owner needs a verified invitation flow and the network layer needs an authorized route. A provider may interpret public link structure. The client retains proof and credential handling. |
| [Vibelight second factor][factor] | Engine | The control owner needs a one-use challenge bound to the attempt, with private input and expiry. Keep it out of portable settings, provider snapshots and logs. |
| [Pyrolight conditional quit][cancel] | Fits | Declare `cancel` to require fresh advertised support and send the checked running app ID. The guard applies to **every** quit with this binding. The host must compare at execution. No unguarded retry. |
| [Android 3D resume of a specific run][instance] and [request][instance-send] | Extend | A restarted app can reuse its ID. Bind a peer-issued opaque instance value to the selected run, compare on recheck and response, and require the peer to compare on mutation. Never expose an editable session identifier. |
| [Nova watch-only join][watch] and [source format][watch-profile] | Engine | A query can spell the hint. The session owner must admit a join against the active format and enforce observer restrictions through reconnect. The host must authorize the role and preserve the owner's stream. |
| [Artemis remote input tile][input-only] and [busy host][input-launch] | Engine | Recognize a projected app tag in the launcher. The session owner must explicitly allow this join without quitting the running app. A video-free path also needs independent input readiness, focus and release. |
| [Hestia prepared session][prepare] | Extend | For an authorized service, pair one preparation result with a release on failed start, cancellation or normal close. The provider owns its request schema and correlation. A separately authenticated management service needs its own authorization. |
| [Nightjar move to this device][move] and [process suspend][suspend] | Extend | Request the chosen paired mutation, show refusal and refresh state. Use ordinary resume only after a successful handoff. The peer alone can interrupt other viewers or pause a process. |
| [Eclipse co-op launch preference][coop-hint] | Fits | Use a declared optional query for a host that already provides a composed source. The host implements panes and display power. Local simultaneous viewers would require independent session and input ownership. |
| [Vibelight host sleep][sleep] | Fits | Reuse the launcher's confirmed `sleep` and [paired service](../sdk/runtime/src/control.rs) for the supported protocol. Acceptance is the observable result. Physical sleep is separate. |

## Paired services

A package cannot currently issue an authenticated request of its own. The [paired client](../sdk/runtime/src/control.rs) already supplies endpoint selection, transport and cancellation. Reuse it for **one declared operation at a time**. Only the active, authorized provider should receive its bounded result. A standalone service with its own authentication can already live outside the client.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [Nightjar native library and add-to-library][native] | Extend | Permit a declared paired read for browsing and a separately approved write for adding a game. The provider parses its JSON and renders rows. Recheck launch eligibility in the ordinary catalog. A new launch namespace is separate work. |
| [KaiC5504 active sessions][sessions], [Nightjar route category][route], [Nightjar hardware metrics][metrics] and [Eclipse host log][log] | Extend | Same bounded read, separate grants. The peer scopes and redacts the reply. The provider filters, polls and displays. Reading another session grants no control over it. |
| [Nightjar synchronized profiles][sync] | Extend | Add a conditional write only when needed. Carry an opaque revision and surface a conflict with its current revision. The provider chooses merge policy. Local presets need no service. |
| [Artemis text clipboard][clip] and [Nightjar PNG clipboard][png] | Extend | Local paste-as-typing [already works](../sdk/runtime/src/desktop.rs). For sync, authorize each paired read or write and format. A trusted provider can use its own OS clipboard access and handle validation, history and echo suppression. Never attach clipboard data to all input events. |
| [Vibelight file upload][upload] and [silverpoetry ranged clipboard files][ranges] | Extend | Start with a bounded binary body. For large objects, add cancellable chunk reads or writes with offset, length, status and selected response metadata. Provider owns file selection, transfer IDs, digest checks, progress and retries. |
| [YunSeoJeong virtual mode change][resolution] | Extend | A paired write returns the host's decision. Keep width, height and rate choices in the provider. If the encoded size also changes, require renegotiation or a new stream. |
| [Nightjar stream diagnosis and reversible trial][doctor] | Extend | Read a scoped snapshot, request a permitted change and retain the returned trial ID for undo. The provider owns diagnosis. The peer must validate the same stream and own reversal. |
| [Nightjar remote clip and record controls][dvr] | Extend | A paired command and status read suffice for the out-of-stream UI when the peer records. No local frame access. In-stream control requires a negotiated message if the peer expects it. |
| [Vibelight PyroWave bandwidth check][probe] | Fits | Reuse the [calibration bridge](../sdk/client/qt/calibrationbridge.h) for the supported probe and budget. An alternate UI can select a recommendation. This does not give a provider raw probe packets. |
| [Nightjar USB forwarding][usb] | Engine | USB needs exclusive device access and a sustained, cancellable duplex transport. A successful HTTP upgrade only establishes the connection. |
| [Moonlight Web peer connection][web-rtc] | Engine | Browser connections need their own negotiation, transport and lifecycle. Prefer a separate adapter or frontend if the desktop viewer is unnecessary. |

## Stream negotiation and feedback

[ANNOUNCE bindings](../sdk/plugins/src/plugins/client_protocol.rs) allow up to four unreserved, nonnegative integer `x-ml-video.*` settings on [Sunshine outside PyroWave](../sdk/runtime/src/session/extended/rtsp.rs). They have no access to DESCRIBE or to a running connection. Sending a preference proves neither acceptance nor a changed encoder.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [MoreOrLessSoftware initial FEC, send rate and exact slices][fec] | Fits | Bind integer settings and choose omission rules. For FEC, preserve an explicit zero if the peer distinguishes it from default. |
| [OnePlay adaptive bitrate negotiation][abr-offer] and [floor][abr] | Extend | The numeric fields fit individually. To match the fork, require a fresh feature bit, allow the transport to merge an admitted response bit, and provide the missing receive samples for the provider’s [reports][abr-report] on that connection. |
| [Nova manual live bitrate][live] and [alantian Android][bitrate] | Extend | A session-scoped paired write plus acknowledgement suffices for a manual step. The provider handles units, step size, returned clamps and stale results. Treat a rate change as a write even with a legacy GET. |
| [V+ local adaptation][adapt] and [Nightjar host feedback][feedback] | Extend | Use existing loss, decode and RTT samples when available. For an in-session provider, deliver missing aggregates asynchronously, then allow the same scoped write or feedback exchange. The provider chooses the controller, periods, hysteresis and silence behavior. |
| [Nightjar negotiated FEC summaries][offer] and [block accounting][blocks] | Extend | Gate the [ANNOUNCE answer][fec-answer] and message on the same offer. The fork's automatic value is signed. Observe block completion, counts and recovery outcome where the transport knows them, including abandoned blocks. The [native handoff](../sdk/runtime/native/transport.c) sees reassembled units. The provider deduplicates, counts, schedules and encodes. A delivered frame's loss count cannot reconstruct those facts. |
| [Aurora presentation phase feedback][phase] and [send][phase-out] | Extend | A pacing provider can already correlate submissions and feedback on supported presenters. Let it propose an admitted outgoing message. An independent observer needs matched timestamps and invalidation only. Keep target, sign and smoothing in the provider. |
| [Artemis server command menu][commands] and [selection][command-send] | Extend | Project the ordered, advertised command list and allow a user-selected index on the authorized control path. Recheck the list or its revision. The peer resolves and authorizes the action. |
| [Nightjar party mixer][party] | Extend | Reuse negotiated control for bounded adjustments. Provider owns channels, labels and slider coalescing. The host mixes audio. The client needs no second PCM stream for this control. |
| [RootBloader cursor updates and ownership][cursor] and [Nightjar shape cache][shape] | Extend | Deliver validated incoming messages and admit sequenced motion versus reliable ownership changes. The provider caches shapes. On Windows and Linux it can draw them on a [`video-draw/1`](draw-plugins.md) layer that watches input. The input owner must arbitrate capture. |
| [MoreOrLessSoftware split frames][split] and [Pyrolight bitstream dialect][dialect] | Engine | A setting can spell the split flag. Only advertise a supported combination of codec, depacketizer and decoder after negotiation. Implement the missing assembly or parser first. |
| [QuantuMobile H.264 level limit][level] | Extend | If a decoder requires this limit, let it declare the constraint before negotiation. The transport validates it and owns the reserved SDP field. |
| [wuliejin parallel TCP video][tcp-video] | Engine | Transport owns socket setup, ordering, loss and shutdown for parallel streams. A connection-count hint alone cannot implement the receiver. |

## Picture and sound

The [media ABI](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/media_provider.h) lends buffers for a call. A replacement renderer gets a window and planar video, and must handle its own graphics. It [excludes linked pacing and repair](../sdk/runtime/src/video/providers.rs). [Live Linux PyroWave](../sdk/runtime/src/video.rs) defaults to direct Vulkan. Replacement decoders, renderers and [CPU filters](../sdk/runtime/src/video/layers.rs) can use planar frames. “Fits” on the planar path does not imply zero-copy support, a mobile port or access to a particular GPU.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [V+ decode duration][decode] | Fits | A renderer opts into `STREAMING_RENDER_DECODE_OUTPUT` and subtracts the matching [decode submission time](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/frame_timing.h). Leave missing timestamps unknown. The provider owns history, percentiles and charts. |
| [Variable pacing in the Moonlight Qt VRR fork][vrr] | Fits | On supported linked presenters use [plan, commit and feedback](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/pacing_provider.h). Keep buffers, scores and thresholds in the policy. Only the presenter waits, submits and matches display events. |
| [Judder repair in the Moonlight Qt VRR fork][repair] | Fits | For a replacement in an existing slot use [repair and timing proposals](core-plugins.md#timing-proposals). DXGI lends a target. On direct Vulkan the provider can select a fraction for the host's FSR shader. An arbitrary new shader needs a different path. |
| [V+ double-rate frame generation][generate] with the stock presenter | Extend | [Repair](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/repair_provider.h) cannot add presentation slots. Offer a bounded extra slot only when the presenter has capacity and an authorized image source. The presenter can decline or drop it. The provider decides what to generate. |
| [iOS NE spatial scaling][metal], [Android side-by-side output][stereo] and [Artemis fit or fill][fill] | Fits | A `video-render/1` replacement may scale, infer depth and compose both eyes inside its output. Use `video-filter/1` only for fixed-size in-place YUV changes. The algorithm and device libraries ship with the provider. |
| [Artemis external display and local control surface][external] with [removal handling][unplug] | Engine | Window placement, focus transfer and hotplug belong to the platform adapter. Offer an output choice and return the effective target. A renderer alone cannot reassign the input surface. |
| [Artemis interactive pan and zoom][zoom] with accurate remote pointing | Extend | A renderer can crop and a mapper can handle gestures. With built-in DXGI, OpenGL or Vulkan a [draw plugin](draw-plugins.md) sets the viewport and the host maps the pointer. Other renderers still need one. Handle letterboxing, resize and reset. |
| [Aurora lost-packet resynchronization][resync] | Fits | For a hardware-capable replacement on a compatible PyroWave path, `send` gets [packet sizes, loss and record-start flags](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/pyro/packets.h). The decoder owns parser state and salvage. It cannot recover packets discarded before admission. |
| [V+ HDR10+ change tracking][hdr] inside the decoder | Fits | A replacement decoder that can read the metadata can sample, hash and count changes locally. Only a consumer beyond the decoder needs a new observation. These counters cannot establish whether a display applied the metadata. |
| [Xbox encoded video recording][record] inside a replacement decoder | Fits | Copy selected units, IDR status and RTP during `send`. Queue the copies with a bound and mux off-thread. The provider waits for a keyframe and writes the video file. Requesting an immediate IDR would be a separate effect. |
| The [same recording][mux] while retaining the stock decoder | Extend | Offer a read-only access-unit observation at the existing handoff. Report drops or discontinuity, never stall playback for the writer. No muxer, recording directory or clip policy in Core. |
| [Nightjar compact statistics][stats] limited to existing measures | Fits | On Windows and Linux use [stats-layout/1 or presentation-timing/1](presentation-timing.md) for built-in rows or an external display. Snapshots can be lost. On both platforms [`video-draw/1`](draw-plugins.md) can paint custom graphics inside the linked presenter. |
| [V+ output gain and queueing][volume] | Fits | An `audio-output/1` provider in the [audio child](../sdk/runtime/src/local_audio.rs) can process and route decoded PCM using the negotiated channels and rate. Honor mute reset. This covers the sink's own policy. |
| [V+ audio presentation clock][clock] for other components | Extend | A sink can already measure locally. To correlate with video, report played sample position, rate, timestamp and discontinuity to the owner. Preserve the clock domain across the child boundary. Queued samples are insufficient. |
| [alantian alternate audio codec][codec] or [LordDeimos passthrough][pass] | Engine | The GameStream worker exposes decoded PCM. A new codec on that connection needs negotiation and a decoder or encoded packet sink. A plugin with its own transport can already deliver encoded bytes via [provider-defined streams](sdk-extensions.md#provider-defined-streams). |
| [V+ microphone capture][mic] and [Nightjar uplink negotiation][uplink] | Engine | A provider can own capture and DSP with OS consent. The transport needs a negotiated, cancellable audio sender with backpressure. Honor mute, permission changes and teardown independently of playback. |

## Input

[Desktop mapping](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/desktop_provider.h) receives focused events after local shortcuts. The [translator](../sdk/runtime/src/desktop/provider.rs) validates up to four reports per event. The [controller source](../sdk/runtime/src/input.rs) is polled separately. A package can return up to 16 samples, but the viewer uses a primary pad for [player one](../sdk/runtime/native/transport.c) and checks each pad for disconnect. [Linked SDL](../sdk/runtime/src/input/sdl.rs) has additional private capabilities.

| Behavior and client evidence | Verdict | Minimum needed and who owns it |
| --- | --- | --- |
| [Artemis trackpad sensitivity and two-finger scroll][touch] | Fits | Track fingers and fractional deltas in `desktop-input/1`, emit relative movement and whole wheel ticks, or delegate an event. Exact high-resolution scroll requires finer output units. |
| [Artemis timed drag and delayed release][drag] and [Nova gyro mouse][gyro] | Extend | Mapping runs only on events. Allow a focused owner-thread poll or requested wake to return the same validated reports. A provider with its own sensor can sample it there. Cancel wakes on reset and never grant a send handle. |
| [iOS NE monitor switch chord][chord] | Extend | The fork sends eight ordered transitions. To reproduce that exact chord from one event, increase the bounded batch capacity or use a validated chord result. No monitor service is needed to press keys. Reading real monitor state is a different request. |
| [iOS NE touch and Pencil passthrough][pen] and [Nightjar native contacts][contacts] | Extend | Add typed contact reports with IDs and cancellation. For pens, the input adapter must first supply tool, pressure, orientation and hover where available. The client normalizes coordinates and releases contacts on focus loss. |
| [Nightjar remaps][map] and [paired Joy-Cons][join] | Fits | Use [face-map](plugins.md#package-contract) for an ABXY permutation on Linux and Windows. A replacement source that reads devices can combine halves, apply dead zones and map basic buttons. Keep the viewer's local disconnect path intact. |
| [Nightjar independent player slots][slots] | Engine | Add per-slot arrival, mask, state, feedback and release to the session route. Give the provider stable device-to-slot association across polls. Never infer identity from array order on reconnect. |
| [Vibelight battery][battery] for the primary pad | Fits | Advertise `STREAMING_CONTROLLER_BATTERY`, return the cached sample after polling and leave unknown readings absent. The viewer owns forwarding and retry. |
| [Nightjar touch, motion and additional pad batteries][motion] | Extend | Reuse the linked route's normalized reports via optional source callbacks. Start with the primary pad. Independently addressed extra pads depend on the slot work above. Keep axis conventions and device quirks in the provider. |
| [Nightjar rumble routing][rumble] and [waveform fallback][wave] | Extend | Deliver approved feedback to the selected device owner, including stop and reset. Keep envelopes, mixing and fallback there. A waveform needs its own bounded data path. Ordinary motor levels cannot reproduce it. |
| [V+ game audio to vibration][bass] | Extend | An output provider can already analyze PCM and drive its own independent device. To share the active controller, route bounded vibration proposals from the audio worker to the pad owner, which handles focus, expiry and competing outputs. |
| [Vibelight Steam Controller attributes and haptics][steam] | Extend | A source can expose compatible buttons today. To retain native features, admit the extra arrival capabilities and route scoped input and feedback. Hardware-specific report parsing stays in the adapter. |
| [Vibelight shortcut menu][menu] and [Artemis virtual buttons][virtual] | Extend | A launcher scene is separate from playback. On Windows and Linux one library can draw the overlay with [`video-draw/1`](draw-plugins.md) and take its clicks and keys with `desktop-input/1`. Controller buttons still go to the game. Reuse validated key or pad results and existing local actions. The provider owns layout, bindings and persistence. |

## Extension tests

**Read-only public server fields** reuse the app-field projection rules at the [authenticated server read](../sdk/runtime/src/control.rs) and carry declared values in a versioned [library snapshot](../ui/windows/README.md). Keep names and bit tests in the package. The backend should select fields from public metadata, enforce size and multiplicity, exclude identity proofs and credentials, and discard stale results on host change. Existing callers without a declaration must get their current response. This one change can support permission badges, availability explanations and co-op affordances. It grants no request authority.

The following scenarios guide further integration testing. [Protocol fixtures](../scripts/test-client-protocol.py) exercise the paired service. [Native fixtures](../sdk/runtime/native/tests/provider_extensions.c) exercise the callback tables. Hardware and peer behavior still require integration tests.

| When existing operations fall short | Smallest interaction to try | Test that would justify it |
| --- | --- | --- |
| The library looks identical but permissions differ | Project selected public values on the current response. | Keep rows fixed and change only a mask. Two packages should interpret the same value differently. Repeat with a missing field, a duplicate scalar, a revoked declaration and a late response from another PC. |
| The user selects two different monitors with identical saved settings | Supply a validated invocation override for one declared parameter. | Alternate choices on two PCs, cancel and resume. Check launch and list preflight independently. Saved defaults must stay unchanged. |
| The necessary data exists only on a new paired route | Start with a read. On an admitted UI action, resolve a package-declared relative operation against the selected peer, then return status and bounded data. Add a write only for an authorized effect. | Swap a monitor reader for a session reader. Reject cross-host redirects, oversized replies and stale completions. Deny a write under a read grant, then verify that the next permitted read works. |
| Identical settings meet different transport offers | At negotiation, match a declared offer. Reserve direction, message identity, size and delivery semantics for the active connection only. Dispatch received data or collect a send proposal at a client-owned callback. | [Nightjar guards a collision][offer] between clock and FEC messages. Try each meaning, both and neither. Core reservations win. No message should cross a reconnect. |
| Identical decoded pictures hide different losses | Opt into the missing observation at its source. Deliver a bounded event or batch with sequence, time domain and loss indication. | Drop one recoverable block, abandon another and stall the observer. Distinguish network loss from observer overflow. The provider computes totals and recovery policy. Playback must continue. |
| A plugin needs to act without a new input event | Allow a wake on the owner thread with the existing validation and release rules. | Press, stop moving, then lose focus before the deadline. Expect no late press, one release for a held button and normal input after refocus. |
| The effect must coexist with an installed provider | Borrow one buffer or accept one draw or feedback proposal at the point of use. Keep the presenter, input owner or audio worker in charge. | Substitute two independent providers. Test skipped work, device loss and partial startup. Check that the host releases each acquired resource once and that a slow optional consumer cannot hold the session open. |

For new native observations, follow the [size and capability checks](../sdk/plugins/src/native.rs) used by decoder timestamps and battery reporting. Preserve old tables and the path with no provider. Do not turn a specific shader identifier, score formula, button layout, menu or packet number into a prerequisite for a second implementation.

## Evidence

Reviewed against Tsuki at `206c864b61c38ca599b9213b2d65350842ae94c5` with local working-tree changes, including pacing. Rows group comparable behaviors or split the same feature when retaining a built-in provider changes the answer. Several projects share code, so the number of cases says little about who originated a feature.

The [local source map](architecture.md#source-references) gives the checkout locations. For this design comparison Vibeshine 3 at `b0c14ddcb063b5d869f2f10b1063255ee749330e` pins `streaming_host_sdk` at `3a641ee76c890552a8f7a7937b0bf5f853803179`. See `src/client/routes.rs`, `examples/client_dialect.rs` (Workshop), `examples/client_text.rs` (Notes), `src/session.rs` and `src/stream.rs` in that SDK.

The starting point was Vibeshine 3's `docs/client-fork-revisions.md` and `docs/client-fork-gaps.md` at `b0c14ddcb063b5d869f2f10b1063255ee749330e`. The screen checked 686 cached client revisions for case-insensitive literals, counting a match once per revision across the named files. These strings were absent in the corresponding pinned upstream files.

| Baseline and files | Compared revisions | Example matches |
| --- | ---: | --- |
| [Moonlight Android HTTP][base-a] | 335 | `virtualDisplay=` in 113, `actions/clipboard` in 110, `hostSessionId` in 1 |
| [Moonlight Qt HTTP][base-q] and [session][base-qs] | 260 | `actions/clipboard` in 7, `virtualDisplay=` in 4, `expectedAppId` in 1 |
| [Moonlight common-c SDP][base-s] and [control][base-c] | 91 | `x-ml-video.sendRateMbps`, `x-ml-video.splitFrame` and `x-ss-video.tcpConnections` each in 1 |

The screen locates candidates. Comments, shared ancestry and computed fields make counts unsuitable as adoption estimates. Detailed rows also use sources outside those files, including iOS, Xbox and other clients. A host route alone was insufficient evidence of a client feature. The survey covers the linked revisions. Other branches and newer releases may differ.

### Reproduce the local checks

Run from the repository root on a configured Linux development machine. The paired checks need loopback sockets.

```sh
cargo build --workspace --locked --offline
cargo test --workspace --locked --offline
cargo test --manifest-path sdk/runtime/Cargo.toml --workspace --locked --offline
python3 scripts/test-client-protocol.py --backend target/debug/tsuki
python3 scripts/test-media-providers.py target/debug/tsuki
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import sdk/client/qml -input ui/windows/tests/tst_launcher_pages.qml
```

The [paired fixture](../scripts/test-client-protocol.py) changes packages on one backend. The co-op binding requests extra rows. Changing only the host mask from 0 to 4 leaves today's launcher snapshot identical. The VR binding changes the query and projects only its two declared tags. Removing the binding restores the stock request and rows. This demonstrates both a working extension and the missing observation.

The [paired launch tests](../sdk/runtime/src/control/protocol_tests.rs), [session tests](../sdk/runtime/src/session.rs) and [media substitutions](../scripts/test-media-providers.py) check selected wire fields, callback execution and cleanup. The remaining assessments are source-based. No upstream host interoperability, live playback or device qualification is implied.

[shelf]: https://github.com/Nonary/moonlight-qt/blob/91af1c8e60ff2b0c6dfe27caa455bab5762d6ad9/app/gui/GameShelf.qml#L7-L35
[order]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/console/LibraryOrder.java#L73-L88
[refresh]: https://github.com/papi-ux/nova/blob/4d6c40f573989a6abc7088a94af9696df05094be/app/src/main/java/com/papi/nova/ui/NovaLibraryLiveRefresh.kt#L18-L41
[athena]: https://github.com/d3adb5/athena/blob/bbf7f8cee5ac1cc2723370459522cf7fb36256f9/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L887-L903
[sources]: https://github.com/karsyboy/Pyrolight/blob/d705bc1d4949b3fec8b1409c9bc27cb9a42fea79/app/backend/nvhttp.cpp#L378-L388
[art]: https://github.com/alantian/moonlight-qt/blob/27d62ee054d09297191eb594fe99c407a62a88de/app/backend/nvhttp.cpp#L592-L605
[vr]: https://github.com/finaltwinsen/VipleStream/blob/a2d36efbc316fd80f4341c4a077b8175a88babc3/moonlight-qt/app/backend/nvhttp.cpp#L333-L401
[coop]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L472-L484
[profiles]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/preferences/GameProfilePreset.java#L45-L86
[display]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L876-L890
[hints]: https://github.com/d3adb5/athena/blob/bbf7f8cee5ac1cc2723370459522cf7fb36256f9/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L1036-L1047
[gamma]: https://github.com/dcatcher9/moonlight-android/blob/dc086417452ba7376c421737189ee58fcfe2b2be/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L895-L902
[require]: https://github.com/alantian/moonlight-qt/blob/27d62ee054d09297191eb594fe99c407a62a88de/app/streaming/session.cpp#L1862-L1898
[permission]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L409-L437
[bits]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L989-L997
[monitors]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L846-L864
[monitor]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L399-L409
[uuid]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L875-L885
[fraction]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L616-L626
[rate]: https://github.com/MoreOrLessSoftware/moonlight-common-c/blob/4be141740d8540df58e9ebf0cb2f02289ea8d8dc/src/SdpGenerator.c#L514-L520
[mode]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L492-L505
[warning]: https://github.com/alantian/moonlight-android/blob/db6c387c7b4f37e888e71cfd14ea8a65d05ab650/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L1181-L1227
[qr]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/preferences/AddComputerManually.java#L73-L101
[invite]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/computers/InternetPlay.java#L123-L136
[factor]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L772-L794
[cancel]: https://github.com/karsyboy/Pyrolight/blob/d705bc1d4949b3fec8b1409c9bc27cb9a42fea79/app/backend/nvhttp.cpp#L276-L306
[instance]: https://github.com/dcatcher9/moonlight-android/blob/dc086417452ba7376c421737189ee58fcfe2b2be/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L509-L532
[instance-send]: https://github.com/dcatcher9/moonlight-android/blob/dc086417452ba7376c421737189ee58fcfe2b2be/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L977-L988
[watch]: https://github.com/papi-ux/nova/blob/4d6c40f573989a6abc7088a94af9696df05094be/app/src/main/java/com/papi/nova/nvstream/http/NvHTTP.kt#L755-L769
[watch-profile]: https://github.com/papi-ux/nova/blob/4d6c40f573989a6abc7088a94af9696df05094be/app/src/main/java/com/papi/nova/nvstream/NovaWatchProfile.kt#L38-L60
[input-only]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L815-L830
[input-launch]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/nvstream/NvConnection.java#L316-L330
[prepare]: https://github.com/Open-Pantheon/hestia/blob/b52eb8f99db2d8ff5945c78c4c373f4842fa18e2/crates/hestia-core/src/lib.rs#L1609-L1645
[move]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native.rs#L150-L166
[suspend]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native_suspend.rs#L12-L36
[coop-hint]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L625-L631
[sleep]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L641-L665
[native]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native.rs#L108-L135
[sessions]: https://github.com/KaiC5504/moonlight-qt/blob/8fcd3d0c736c979142ed1391b7b5c5e3816e9303/app/backend/nvhttp.cpp#L439-L462
[route]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/network_path.rs#L17-L31
[metrics]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/hardware_metrics.rs#L253-L270
[log]: https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L746-L770
[sync]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/hub.rs#L168-L204
[clip]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L922-L937
[png]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/clipboard_image.rs#L177-L206
[upload]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L1048-L1076
[ranges]: https://github.com/silverpoetry/moonlight-qt/blob/933e41a9c09033ae61d9b64a0f6c220b08147a5f/app/backend/nvhttp.cpp#L881-L925
[resolution]: https://github.com/YunSeoJeong/moonlight-android/blob/7177a02f4653dba625d5997a4290ec3b09549e12/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L955-L975
[doctor]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native_doctor.rs#L12-L30
[dvr]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native_dvr.rs#L21-L57
[probe]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L235-L252
[usb]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/usb.rs#L1-L33
[web-rtc]: https://github.com/linckosz/moonlight-web/blob/624ecb083c98343bc89fd5233de9ffbf1ee128f0/bootstrap/v1/tunnel.js#L1090-L1106
[fec]: https://github.com/MoreOrLessSoftware/moonlight-common-c/blob/4be141740d8540df58e9ebf0cb2f02289ea8d8dc/src/SdpGenerator.c#L392-L414
[abr-offer]: https://github.com/OnePlay-Internet/moonlight-common-c/blob/fb918cd556cd49a22f4acf78a58372201e5f0128/src/SdpGenerator.c#L273-L282
[abr]: https://github.com/OnePlay-Internet/moonlight-common-c/blob/fb918cd556cd49a22f4acf78a58372201e5f0128/src/SdpGenerator.c#L383-L392
[abr-report]: https://github.com/OnePlay-Internet/moonlight-common-c/blob/fb918cd556cd49a22f4acf78a58372201e5f0128/src/AbrReport.c#L1-L17
[live]: https://github.com/papi-ux/nova/blob/4d6c40f573989a6abc7088a94af9696df05094be/app/src/main/java/com/papi/nova/manager/NovaLiveBitrateController.kt#L139-L190
[bitrate]: https://github.com/alantian/moonlight-android/blob/db6c387c7b4f37e888e71cfd14ea8a65d05ab650/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L1126-L1140
[adapt]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/nvstream/http/AdaptiveBitrateService.kt#L252-L298
[feedback]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/foundation.rs#L359-L386
[offer]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/handshake.rs#L636-L654
[fec-answer]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/tests.rs#L591-L614
[blocks]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/control/session/fec.rs#L147-L203
[phase]: https://github.com/Koloses/aurora-qt/blob/2c574a9e79da5b3fa95bab90ffd3d322f5d63ac0/app/streaming/video/pyrowavedec.cpp#L944-L954
[phase-out]: https://github.com/Koloses/aurora-qt/blob/2c574a9e79da5b3fa95bab90ffd3d322f5d63ac0/app/streaming/video/pyrowavedec.cpp#L1036-L1047
[commands]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/GameMenu.java#L274-L284
[command-send]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L3996-L4002
[party]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/control/party_audio.rs#L95-L135
[cursor]: https://github.com/RootBloader/moonlight-common-c/blob/764d83d16adcb775d806814779f1bea67c62c941/src/ControlStream.c#L1797-L1812
[shape]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/ui/HostCursorShapes.java#L103-L135
[split]: https://github.com/MoreOrLessSoftware/moonlight-common-c/blob/4be141740d8540df58e9ebf0cb2f02289ea8d8dc/src/SdpGenerator.c#L405-L408
[dialect]: https://github.com/karsyboy/moonlight-common-c/blob/6c1932630a5663a9d6b44a2a2e51a9af5435958e/src/SdpGenerator.c#L450-L466
[level]: https://github.com/QuantuMobileSoftware/moonlight-common-c/blob/9f1897149c963d5aed620343d34e822993587810/src/SdpGenerator.c#L187-L195
[tcp-video]: https://github.com/wuliejin/moonlight-common-c/blob/b71a580158e0ad56f64da10649be757af38d0f0d/src/SdpGenerator.c#L315-L325
[decode]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.kt#L1988-L2009
[vrr]: https://github.com/Nonary/moonlight-qt/blob/91af1c8e60ff2b0c6dfe27caa455bab5762d6ad9/app/streaming/video/ffmpeg-renderers/pacer/vrrpacingworker.cpp#L505-L527
[repair]: https://github.com/Nonary/moonlight-qt/blob/91af1c8e60ff2b0c6dfe27caa455bab5762d6ad9/app/streaming/video/ffmpeg-renderers/fsr/vulkanrepair.cpp#L179-L208
[generate]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/framegen/FramegenRuntimePlanner.kt#L27-L48
[metal]: https://github.com/TimmyOVO/moonlight-ios-NE/blob/c99e11a3244761bf6c73ff72bdb52c28a2a0a1cc/Limelight/Stream/StreamViewRenderer.m#L224-L249
[stereo]: https://github.com/dcatcher9/moonlight-android/blob/dc086417452ba7376c421737189ee58fcfe2b2be/app/src/main/java/com/limelight/utils/Stereo3DRenderer.java#L1615-L1642
[fill]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L1606-L1627
[external]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L820-L831
[unplug]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L1011-L1037
[zoom]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/Game.java#L480-L496
[resync]: https://github.com/Koloses/aurora-qt/blob/2c574a9e79da5b3fa95bab90ffd3d322f5d63ac0/app/streaming/video/pyrowavedec.cpp#L974-L992
[hdr]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/video/Hdr10PlusMetadataTracker.kt#L23-L76
[record]: https://github.com/TheElixZammuto/moonlight-xbox/blob/d6c0636403ebfcee9071732f5ee10bb947c2ba44/Streaming/FFmpegDecoder.cpp#L468-L513
[mux]: https://github.com/TheElixZammuto/moonlight-xbox/blob/d6c0636403ebfcee9071732f5ee10bb947c2ba44/Streaming/FFmpegDecoder.cpp#L684-L718
[stats]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/video/PerformanceOverlay.java#L22-L37
[volume]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/audio/AndroidAudioRenderer.kt#L399-L419
[clock]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/audio/AndroidAudioRenderer.kt#L331-L346
[codec]: https://github.com/alantian/moonlight-common-c/blob/2fb11e1929a3822e54abaa8990de4b5e049fc051/src/SdpGenerator.c#L579-L585
[pass]: https://github.com/LordDeimos/moonlight-common-c/blob/daaf3289028566cbb03d1c0d25724f174eb5234e/src/SdpGenerator.c#L525-L531
[mic]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/audio/MicrophoneCapture.kt#L124-L152
[uplink]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/handshake.rs#L657-L674
[touch]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/binding/input/touch/RelativeTouchContext.java#L234-L288
[drag]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/binding/input/touch/RelativeTouchContext.java#L174-L210
[gyro]: https://github.com/papi-ux/nova/blob/4d6c40f573989a6abc7088a94af9696df05094be/app/src/main/java/com/papi/nova/ui/GyroAimController.kt#L65-L90
[chord]: https://github.com/TimmyOVO/moonlight-ios-NE/blob/c99e11a3244761bf6c73ff72bdb52c28a2a0a1cc/Limelight/Input/StreamView.m#L287-L315
[pen]: https://github.com/TimmyOVO/moonlight-ios-NE/blob/c99e11a3244761bf6c73ff72bdb52c28a2a0a1cc/Limelight/Input/PassthroughTouchHandler.m#L57-L100
[contacts]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/GameNativeTouchSender.java#L294-L334
[map]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/ControllerButtonMap.java#L41-L57
[join]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/JoyConPairing.java#L47-L90
[slots]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/ControllerSlotRouter.java#L375-L425
[battery]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/streaming/input/steamcontroller/steamcontrollerhost.cpp#L348-L354
[motion]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/ControllerUsbRouter.java#L583-L622
[rumble]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/ControllerRumbleRouter.java#L123-L151
[wave]: https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/haptics/WaveformPcmToRumbleFallback.java#L59-L112
[bass]: https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/audio/AudioVibrationService.kt#L131-L153
[steam]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/streaming/input/steamcontroller/steamcontrollerhost.cpp#L118-L173
[steam-feedback]: https://github.com/Nonary/moonlight-common-c/blob/f0de13cb6e6b7ac5b81c91ad4f9107398e86a024/src/Limelight.h#L661-L670
[steam-attributes]: https://github.com/Nonary/moonlight-common-c/blob/f0de13cb6e6b7ac5b81c91ad4f9107398e86a024/src/Limelight.h#L1027-L1031
[menu]: https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/streaming/shortcutmenu.cpp#L359-L393
[virtual]: https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/binding/input/virtual_controller/VirtualControllerConfigurationLoader.java#L84-L118
[base-a]: https://github.com/moonlight-stream/moonlight-android/blob/b33c5453ca91370e2802d8596dc24543fadcc672/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L629-L807
[base-q]: https://github.com/moonlight-stream/moonlight-qt/blob/c8b3e89113a08457ca3ec0d17a8dbc822f3d581e/app/backend/nvhttp.cpp#L259-L405
[base-qs]: https://github.com/moonlight-stream/moonlight-qt/blob/c8b3e89113a08457ca3ec0d17a8dbc822f3d581e/app/streaming/session.cpp#L1-L50
[base-s]: https://github.com/moonlight-stream/moonlight-common-c/blob/268247a0165e806bfd842b4adb2442b269213e04/src/SdpGenerator.c#L234-L264
[base-c]: https://github.com/moonlight-stream/moonlight-common-c/blob/268247a0165e806bfd842b4adb2442b269213e04/src/ControlStream.c#L286-L301
