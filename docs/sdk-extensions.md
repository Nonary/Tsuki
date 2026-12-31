# Client SDK extensions

The [fork catalog](client-forks.md) identified 38 places where a provider needed more access. The [case map](#case-map) records the public path and verification limits for every case. The package owns feature behavior, wire layouts, UI, storage and history. The viewer owns scheduling, presentation, focus and cleanup. The [streaming providers](../sdk/runtime/stream-providers.md) own authentication and transport. GameStream supplies both roles by default.

These are [package bindings](core-plugins.md). No new package is selected by default. A downloaded catalog entry cannot select native code or grant a route. Linux and Windows isolate supported package libraries by default. Review the [worker paths and restrictions](../sdk/runtime/sandbox-providers.md) before choosing an interface. In explicitly trusted native mode the library has full application access.

## Optional library display contributor

Tsuki can ask up to eight reviewed SDK workers for aliases, shelf order and filtering
on a selected group of games. The operator selects this separately for each
launcher process. No worker is selected by default. Build and inspect the
[SDK example](../sdk/groups/README.md#one-approved-application-call) with
the matching client companion. Verify the image, manifest, review and
the exact title selection before using the displayed receipt.

```sh
tsuki-launcher --library-view /absolute/path/to/review.json APPROVED_RECEIPT ENDPOINT HOST_ID_HEX APP_ID [APP_ID ...]
```

To add another independently approved contributor, insert
`and /absolute/path/to/second.json SECOND_RECEIPT` before the endpoint.
Each receives only the selected original titles and numbered slots. The
first changed title and the first nonzero order win independently in the
order listed. Any contributor can suggest hiding a row. A failed review,
worker failure or invalid result discards the entire set of suggestions.
The companion must support this syntax too.

Use the Qt launcher executable (`UI\Tsuki.exe` on Windows). Replace the
placeholders with values from the paired library. The host identity is
the lowercase hex value in `libraryIdentity()`. App IDs are exact strings.
The worker receives the current titles for those IDs on each matching
snapshot, including titles you hid locally if you explicitly selected
their IDs. It receives temporary numbered slots. Endpoint, host identity,
app IDs, artwork, running state, preferences, fields and launch permissions
stay with the application. A different identity, missing selected game or
unavailable worker leaves all original games intact.

The stock shelf keeps the original name and labels each contributed alias.
Search matches either name. **View All Apps** restores all original titles
and order. Running games, direct launch targets and the last visible shelf
remain accessible. Confirmation and stream selection use the original
catalog. Alternate launchers can read the optional [display data](../sdk/client/qt/README.md#optional-library-view)
or ignore it. Omit the flag to disable the worker. A core isolation opt-out
never loads this worker into the launcher.

On Linux, build the [launcher actions fixture](../examples/providers/controller-launcher/README.md)
and run the test below with a built companion or a modular package directory.
The script stages its own synthetic provider, titles and disposable profiles.
It tests the same display worker in linked and isolated scenes and verifies
that removing the worker restores the unmodified catalog. Omit `--launcher`
to test only the companion and worker on Linux or Windows.
With `--launcher`, add `--measure 15` on Linux to compare interleaved
library command runs with and without the worker after warmup. The test
reports wall and CPU time, largest-process peak RSS and companion message
sizes. It excludes rendering, remote traffic and approval time.

```sh
cargo build --locked --manifest-path sdk/groups/Cargo.toml --example library_view
python3 -B ui/windows/tests/test_library_view.py /path/to/tsuki \
  sdk/groups/target/debug/examples/library_view --launcher /path/to/test-launcher-actions
```

## Provider-defined streams

A live session provider can [submit records directly](../sdk/runtime/stream-providers.md#stream-io) to these same outputs. For a standalone transfer a launcher or transport plugin can feed its own stream to the backend without a GameStream connection. Start one `tsuki data-stream-v1 data-output` process for a general byte stream or `tsuki data-stream-v1 audio-output` for framed audio. The caller owns the source, authorization, network protocol and timing. The backend resolves a trusted package binding, delivers the bytes and applies backpressure through the pipe. It never selects a URL, codec or plugin from incoming data. This command works independently or alongside a viewer. Each process owns a separate provider instance. Start a new process for a different descriptor. An opaque stream can carry its own format changes in its records.

Use [StreamingDataOutputV1](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_extensions.h) with `STREAMING_DATA_VIEW` for `data-output/1`. For `audio-output/1` use `StreamingAudioOutputExV2` with `STREAMING_ROLE_V2 | STREAMING_DATA_VIEW`. Neither path requires a device in Core. The [test consumer](../sdk/runtime/native/tests/data_output.c) builds using the public headers alone.

1. Write one UTF-8 JSON descriptor followed by LF. It must contain a nonempty printable ASCII `encoding` token. Audio also needs positive `channels`, `rate` in Hz and `frame_bytes` for one interleaved frame. The optional `speaker_mask` is zero for unspecified positions. A nonzero mask must have one bit per channel. Use provider fields for layouts a mask cannot describe. The original descriptor, including custom fields, is available to the provider. The header budget is 64 KiB.
2. Wait for a JSON line `{"ready":true}`. The provider accepts the descriptor at `STREAMING_DATA_BEGIN` before payload delivery. It decides which encodings and layouts it supports.
3. Write any number of records. Each starts with an unsigned 64-bit big-endian byte count followed by exactly that many bytes. If `frame_bytes` is nonzero, the whole record must contain complete frames. The provider receives ordered `STREAMING_DATA_CHUNK` callbacks with the logical `record_bytes`, byte `offset` and borrowed chunk. The 64 KiB working buffer splits large records, including frames larger than the buffer. Use offsets to reconstruct boundaries. There is no fixed transfer cadence.
4. Write an eight-byte zero count to finish. Require `{"complete":true}` and successful exit. A nonzero callback result, incomplete record or missing terminator aborts the transfer. Only a complete transfer receives `STREAMING_DATA_END`. The provider should discard uncommitted work on close without that event. Keep stdout free for the protocol.

These two descriptors work with the test consumer.

```json
{"encoding":"pcm_f32le","channels":12,"rate":192000,"frame_bytes":48,"speaker_mask":4095}
```

```json
{"encoding":"test/custom","attributes":{"scale":[1,7]}}
```

The generic pipe treats payloads as bytes. It neither resamples nor infers timestamps, frame duration, speaker order or byte rate. A plugin can define its own record contents and metadata. See the [public stream tests](../scripts/test-sdk-streams.py) for complete producer examples.

## Paired operations

Add an optional `extensions` object to the [client-protocol/1 data file](client-protocol.md). Here is an example with arbitrary peer names.

```json
{
  "extensions": {
    "server_fields": ["SupportsOptions", "Entry"],
    "repeated": ["Entry"],
    "start_fields": ["Notice"],
    "parameters": [{"on":"launch","field":"choice"}],
    "routes": [
      {"operation":"options","path":"sample/options","method":"GET",
       "scope":"paired","write":false,"requires":"SupportsOptions","max_reply":4096},
      {"operation":"update","path":"sample/{item}","method":"PUT",
       "scope":"connected","write":true,"content_type":"application/json",
       "max_body":1024,"max_reply":4096}
    ]
  }
}
```

* After `snapshot`, a replacement launcher reads `backend.serverFields()`. Values are arrays of plain strings. Scalars must occur once. A name listed in `repeated` preserves eight values by default. For an ordered server list, set `"list_limits":{"Entry":32}` to choose a limit from 1 through 256. An oversized list is omitted in full and named in `overflow` or `backend.serverFieldOverflow()`. Missing, nested, invalid and ambiguous fields are omitted. The limits are 16 names per list, 256 bytes per value, 4 KiB per ordinary projection, 256 KiB for a server projection with explicit list limits and 2,000 bytes for the launch projection forwarded to Qt. Only declare public data.
* Call `backend.peerOperation(endpoint, {operation: "options"})` for the current library. A true return means the bridge started the operation. Listen for `operationReply(reply)` and `done(ok)`. The bridge handles one child at a time. Use `cancelPeerOperation()` to stop waiting. Cancellation cannot undo an accepted write.
* Pass one selection with `backend.runWithFields("stream", endpoint, args, {values: {choice: "d1"}})`. The provider can use the same mechanism for a qualified rate it already knows. The launch preflight honors `applist` parameters. Declare `launch` and `resume` separately. Values default to 1–64 byte tokens. Add `"opaque":true` to a parameter to allow plain text up to 512 bytes. Core percent-encodes the complete value once. No preferences change. Listen for `startFields(fields)` after an accepted launch or resume.
* For measured rates, declare `"refresh_millihz":true` and `"announce":["x-ml-video.rate"]`. The invocation can include `"refresh_millihz":59940,"announce":{"x-ml-video.rate":59940000}`. This puts 59.940 in the launch or resume mode for a selected 60 FPS stream. The rate must be within 1 Hz of the integral mode, between 10 and 9999 Hz. Local decode and pacing retain the selected mode. The provider supplies any other units. Saved and per-start ANNOUNCE fields share a four-field limit.
* Optional `"app_uuid":"UUID"` copies a single token from the freshly matched app into the reserved `appuuid` parameter. Optional `"instance":{"source":"Instance","field":"runId","echo":"Confirmed"}` requires a unique run token, a fresh comparison and a matching response on resume. The launcher carries a host and app bound stamp from the snapshot. A direct CLI resume selects during preflight. Add `"reject":["0"]` inside `instance` to exclude a sentinel and `"require_start":true` to require a valid issued value in the launch response. Connected requests recheck it. The peer must compare the token atomically when resuming.
* Other frontends can read the optional `fields HEXJSON` and `run HEXSTAMP` lines after `meta` in `ui-library-v3`, and `ui-fields HEXJSON` on stream startup. Pass the stamp as `run` inside `--invocation=HEXJSON` with `--library-host=HEXID`. Invocation JSON appears in process arguments. Use only public values. For a paired call use `ui-operation-v1 IP:PORT HEXID` with one JSON object on stdin.

The [paired service](../sdk/runtime/src/control/routes.rs) resolves up to 32 named operations on the selected PC over pinned HTTPS. Declare a relative path without a leading slash, method, scope, write grant and maximum reply size. Only GET may use a read grant. PUT, PATCH, POST and DELETE require writes. A GET with side effects must also declare a write. Optional `requires` checks a fresh true or 1 field. A path variable occupies a whole segment after the first one. A call supplies values, never an authority, method, arbitrary header or raw query.

```json
{"operation":"update","write":true,"path":{"item":"a"},"body":"7b7d","if_match":"\"v1\""}
```

`body` is hex. Optional `query` maps declared keys to strings. `range:[first,last]` requests an inclusive interval. `content_range:[first,last,total]` must match the body. The reply contains HTTP `status`, hex `body`, and optional `etag`, `range` and `content_type`. Check status even after a successful call. A conflict can include a new revision. Redirects fail. Ordinary requests and replies allow up to 1 MiB per direction. A connected call must also fit the buffer capacity supplied to `poll`, including JSON and hex. Connected routes use the same 2,200,000-byte command budget as paired calls.

Route declarations can opt into the following behavior.

* `request_headers` and `response_headers` each list up to eight distinct public `X-` names. Use the exact declared spelling in the call and reply `headers` maps. Values are printable ASCII up to 512 bytes. Duplicate response headers are omitted. Never declare secrets. Set `conditional_read` on a read and supply `if_none_match` to receive a 304.
* `timeout_secs` sets the socket read timeout from 1 to 180 seconds. The default is five seconds. `http_port_offset` selects HTTPS on the paired PC at its base HTTP port plus a nonzero offset from −32 to 32. The result must be at least 1024. The same server certificate pin and paired client identity are mandatory. The caller cannot select another address or trust root.
* For a large single entity set `"scope":"paired","stream":true` and declare explicit unsigned 64-bit byte grants in `max_body` and `max_reply`. These limit the total bytes per request and response. The transfer uses bounded chunks independent of those totals. A separate frontend process can run `ui-transfer-v1 IP:PORT HEXID`. Write one JSON call followed by LF, then exactly `length` raw bytes. Use `length:0` on a read and omit `body`. Read one JSON reply line with an empty body, then repeated four-byte unsigned big-endian lengths followed by that many bytes. Require a zero-length terminator and successful exit before accepting the transfer. Terminate the child to cancel and discard partial output. Check the HTTP status independently. A provider owns file access, checksums and retry policy.

Use `paired` before playback or `connected` from the active session worker. A connected call rechecks the current app and any selected run. To tie work to one launch, declare separate write operations in the `prepare` and `release` scopes. Supply both calls as `prepare` and `release` in the invocation, including the provider's correlation value. Both are checked before starting. HTTP 2xx is sufficient by default. Set `extensions.check_prepare` to true to require the `StreamingSessionHooksExV1.prepare` callback when a preparation was requested. The callback must exist before the request can run. Inspect the operation reply JSON and return 1 to continue, 0 for refusal with no lease, or another value to abort with cleanup. A decision timeout after two seconds also aborts with cleanup. Tsuki attempts the declared release once on teardown, cancellation or startup failure after acceptance. The peer owns expiry if the reply is lost or release fails.

### Isolated launcher requests

The [Qt scene protocol](../sdk/client/qt/sceneprotocol.h) exposes a subset
of paired operations after library approval. Read public projections with
`serverFields()`, `serverFieldOverflow()`, game `fields` and `startFields`.
`runWithFields` accepts up to eight token values, a bounded
`refresh_millihz` and up to four nonnegative ANNOUNCE integers for a stream.
The companion still verifies the provider declaration and selected game.
The host presents the proposed values before playback.

Use `peerOperation(endpoint, {operation: "sample"})` for a declared paired
read. Only bounded token maps for `path` and `query` are optional. Requests
are bound to the current library, require an app prompt and allow one new
read per second. Call `cancelPeerOperation()` to withdraw. Listen for
`operationReply` and `done`. The app forwards the status, optional ETag,
content type and at most 64 KiB of hex-encoded response bytes. Cancellation
and a 30-second execution timeout stop the companion. A provider must
declare only public, side-effect-free reads for this use. The app cannot
determine confidentiality or side effects from the returned bytes.

Conditional reads may also supply a printable ASCII `if_none_match` value up
to 256 bytes. A byte `range` may supply two inclusive integer offsets; the
launcher limits each requested range to at most 1 MiB and the trusted paired
route rechecks it against the provider grant. The isolated call does not pass
arbitrary request headers, request bodies, write grants, or content ranges.

An approved isolated `test-network` request emits `connectivityResult` with a
map containing `status` (`clear`, `blocked` or `inconclusive`) and `blocked`.
The blocked list contains only TCP 47984, 47989 and 48010, and UDP 47998,
47999, 48000 and 48010, matching the fixed connectivity check;
the scene receives no endpoint, address or raw diagnostic text.

Opaque free text, arbitrary request bodies and headers, writes and paired
prepare/release hooks stay in the trusted application or a separately
authorized provider. Those capabilities can disclose private data or
change remote state and need a separate policy. Launcher QML never receives
pairing PINs, credentials or genuine multiseat generation values. Pass the
opaque generation from `launchOptions()` back to the same library on quit.
The app rechecks the requested session and uses the authenticated value.

For artwork, call `artwork.reset(endpoint, backend.libraryIdentity())`,
`setRevisions(games)`, `cached(appId)` and `queue(appId)` after receiving
a snapshot. The host schedules the first 64 covers and accepts up to 256
additional current-library requests per snapshot. The existing limit of
64 cache misses per library visit still applies. The worker keeps at most
64 re-encoded PNG thumbnails (130 × 181 pixels and 96 KiB each at most).
Use the URL supplied with `artwork.ready` directly. A local cache filename
is available only to a trusted scene.

## Stream callbacks

A package can supply `core-plugins/session-hooks.json` with a matching shared library and the [StreamingSessionHooksV1 table](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/session_hooks.h). The [test module](../sdk/runtime/native/tests/provider_extensions.c) consumes the public headers. Use regular portable settings for provider policy.

```json
{"contract":"session-hooks/1","id":"core.session-hooks.sample","name":"Sample"}
```

[Several hooks](core-plugins.md#run-several-plugins-together) can run in one session, each on its own thread. A hook gets the grants of the [client protocol file with the same name ending](client-protocol.md#several-files). `prepare` is called only for the plugin that declared the operation. If two hooks both review a reply and disagree, the session aborts and releases it.

The client protocol artifact declares transport grants. For example, put the following object under `extensions.transport`.

```json
{
  "samples": true, "units": false, "poll_ms": 50, "max_h264_level": 42,
  "channels": [{
    "offer":"x-sample.flags","mask":16,"value":16,"flags":128,
    "answer":{"x-ml-video.sample":-1},
    "messages":[
      {"id":24576,"max":64,"receive":true,"reliable":true},
      {"id":24577,"max":8,"exact":true,"send":true,"reliable":false}
    ]
  }]
}
```

The [negotiator](../sdk/plugins/src/negotiation.rs) matches one numeric DESCRIBE attribute, optionally masked. Set `member:true` for membership in a comma-separated decimal or hexadecimal list. The parser combines all lines of a list and rejects malformed members and repeated scalar offers. Optional `unless:{"offer":"x-other","value":12}` suppresses a channel if another list contains that value or is ambiguous. For an outgoing command advertised in authenticated metadata, `offer:"server.Entry"` alone gates a send-only channel on the ordered list. The client rechecks that list before sending. The provider encodes the selection and the peer must authorize it.

Each file can declare at most 16 channels and 32 message bindings. Core reserves mandatory native types, attributes and feature bits. For a numeric offer, set `priority` from 0 through 255 (default 0). Higher numbers claim message IDs first. An eligible channel takes its IDs, variants, flags and answers together. If any ID is already claimed, the entire channel is skipped. Declarations with the same ID in different channels must use different priorities. Optional native bindings such as capture timing win ties at 0. An absent, excluded or invalid offer claims nothing.

Signed video answers require a compatible non-PyroWave Sunshine offer. The H.264 limit applies only to H.264. Live extension messages use encrypted Sunshine control, at most 65,500 bytes each. Use `reliable:true` for reliable delivery or `reliable:false` for sequenced delivery. Only the latter may set `unsequenced:true`. Optional `group` selects the generic ordering channel 0 or a separate group 6–15. Unsupported peer groups fail locally. For multiple sends sharing one ID, declare distinct 16-bit `variant` values within one channel. Only variant zero may receive. Proposal and connected-context keys combine the low 16-bit ID with the variant shifted left 16 bits. Only the ID goes on the wire.

The [session worker](../sdk/runtime/src/session/wire.rs) owns open, callbacks and close. Match the hook and protocol suffix, for example `core.session-hooks.example` and `core.client-protocol.example`. Only the selected matching declaration can supply its hook's projected fields, preparations, messages, unit bytes and routes. On connection it receives UTF-8 JSON with `app`, `resume`, `values`, `server`, `start`, `prepared`, `messages`, `flags` and `answer` as applicable. The metadata projections wrap a `fields` object. The IDs, flags and attributes describe admitted extensions.

* `samples` enables block outcomes, arrivals with RTT, decoder output, submission and matched presentation feedback, plus played audio clocks when supplied. Match video by frame and RTP, then presentation events by ID. A refresh reference and a measured flip have separate kinds. Timestamps use the viewer's monotonic microseconds. Zero means unavailable.
* `units` separately enables borrowed encoded bytes on arrival. Copy before returning. The queue reserves eight sample slots and sixteen inbound message slots. Neither producer waits for a provider callback. A `gap` reports missed delivery or discontinuity. A blocked callback or peer request can cost samples. Keep disk work on a provider-owned queue.
* Set one nonzero `poll_us` or `poll_ms` to request an interval between proposals. Actual timing depends on scheduling and callback cost. Omitting both disables polling. Media delivery and the independent stream pipe do not depend on this interval. Return idle, a binary message or a connected route call. `result` echoes the provider tag and local acceptance, with JSON for a completed HTTP exchange. A queued send proves no peer action. Inbound messages may arrive independently. Send results are drained separately before polling. Pending work expires with the connection.
* With `STREAMING_EXTENDED_FACTS` and the full `StreamingSessionHooksExV1` size, the worker can call `counters` before each sample poll. `StreamingCountersV1` groups cumulative terminal block counts by outcome. It also provides video UDP bytes before decryption, packet dispositions, successful recovery requests, frame counts, decoded duration and current ingress depth and drops. A dropped callback does not erase those totals. Intervals, ratios, thresholds and history belong to the provider. Extended observers also get `STREAMING_PRESENT_CALL` with the sampled submit clock and `STREAMING_DISJOINT` on a timing reset. Invalidate correlations on a gap or reset.

For independent, message-only cooperation use a [dedicated control hook](../sdk/runtime/sandbox-providers.md#a-dedicated-control-hook). The trusted operator reviews `plugins peers-v1 stream` separately. A `controlPeer` hook has a private process, a bounded asynchronous request and reply to one approved method, and no access to the connected transport or viewer actions.

### Automatic playback access

On Linux and Windows, private sandbox plugins that only work with local audio,
video or timing can start without a prompt. For example, a color filter can
read and change the current picture. This gives it no file or network access.
Tsuki still checks each requested feature. Adding menu controls or settings
requires review, and unsupported combinations remain unavailable.
See the [viewer rules](../sdk/runtime/viewer.md) for the exact limits.

### Request frame access during playback

A private session hook can request `video.frame.read`, `video.frame.write`,
`video.frame.transform` or `video.frame.generate`. Each capability applies to the active playback. Read and transform expose potentially private
picture data. Write can replace a picture without seeing the original. Generate
supplies an additional picture for an available presentation slot. It cannot
replace the original. Request read separately if the generator needs input pixels.

See the [frame protocol](../sdk/runtime/viewer.md#read-replace-transform-or-generate-frames)
and [C example](../sdk/client/examples/viewer/paint/paint.c). An approved CPU frame
hook may disable direct presentation. For GPU effects, use the reviewed draw
plan so Tsuki retains ownership of the rendering context.

## Existing media slots

Use [provider_extensions.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_extensions.h) with the original contract ID and the full table size. Base `StreamingMediaV1` and `StreamingControllerMediaV1` packages keep their ABI. Set `STREAMING_EXTENDED_ROLE` for `StreamingMapperV1`, `STREAMING_EXTENDED_FACTS` for `StreamingSessionHooksExV1`, or `STREAMING_ROLE_V2` for the following video, controller and audio tables. Pointers are borrowed. Keep callbacks bounded on the owning thread.

**Migration from the draft.** Update and rebuild any package using the earlier extended filter, controller or audio table. The loader rejects those layouts. For a numeric offer that previously requested precedence over capture timing, use `"priority":1`. The old boolean field is no longer accepted.

* **Video filter** draws layers into the existing planar picture and returns normalized source and destination rectangles. The pointer mapper uses the accepted picture’s transform. After a real picture is accepted, `StreamingVideoLayerV2.schedule` may return zero or propose strictly increasing microsecond offsets inside the supplied interval. Respect the supplied capacity (currently four). Pair it with `extra`, which receives the original zero-based index and fresh pixels from the same real picture. Return 1 to request submission. An opportunity expires at the next offset or interval end. New real pictures, unavailable capacity and missed deadlines take precedence. `submitted` reports local admission. Alternatively, supply only `redraw` for idle repaint requests. The presenter checks at intervals of at least 16 ms, re-filters the last accepted layer input and assigns a fresh ID. Linux PyroWave reads back the GPU picture and uploads the result when a CPU filter is enabled.
* **Desktop input** receives focused events and polls, pressure when available, contact support, time and the viewport. Return up to 16 validated reports or delegate an event. The base mapper keeps its four-report capacity. Contact phases and pen codes use the pinned Limelight API. SDL2 supplies touch pressure. A provider with device access can supply additional pen data. Use `STREAMING_LOCAL_ACTION` with a declared action ID in `x` for window, capture and existing viewer commands. `STREAMING_PAD_BUTTONS` replaces this mapper’s contribution to the primary pad with the standard button mask in `x` (allowed bits `0xf3ff`). Zero releases it. Focus loss or reset clears it without clearing physical buttons.
* **Controller source** can implement the callbacks in `StreamingPadSourceV2` independently. Return 1 from `attached` for each additional controller index to route (1–15). Keep indices stable. `battery_at` optionally supplies readings for attached indices. Missing or invalid readings leave input attached. Primary battery follows the existing `STREAMING_CONTROLLER_BATTERY` contract. Primary `details` supplies motion, two contacts, supported buttons and capabilities. `surface` can supply a second contact surface. If the transport requires a native arrival descriptor, fill exactly the buffer supplied to `attributes` for index 0. The family and capabilities determine the layout. Cache the data for repeated polls. Primary `feedback` runs on the polling thread. Reset stops outputs and drops pending feedback. For length-delimited waveform and device data, add `STREAMING_DATA_VIEW` and use `StreamingPadSourceExV2.payload`. Scalar effects still use `feedback`. The original inline array is only for legacy reports.
* **Controller snapshots** use the alternative `StreamingPadSnapshotSourceV1` table with only `STREAMING_PAD_SNAPSHOT`. The viewer owns the device handles, visibility, order and feedback destinations. `map` receives the visible controllers with attachment tokens. Explicit per-device consent adds motion, contact and power readings and enables an optional `feedback_at` veto. Keep a pass-through mapping for missing grants. See [controller assist](../sdk/client/examples/controllers/README.md) for the complete provider, permission limits and migration steps.
* **Audio output** can implement `StreamingAudioOutputV2.clock` to report played position, positive device rate, timestamp and discontinuity. The worker supplies the clock domain and translates timestamps to viewer time. With `STREAMING_ROLE_V2 | STREAMING_DATA_VIEW`, `StreamingAudioOutputExV2.submit` receives the actual format, byte length and frame stride. The clock callback is optional. Decoded worker blocks are complete `STREAMING_DATA_CHUNK` events without a descriptor. Standalone streams also deliver begin and end events. Inspect the encoding before interpreting any bytes.
* **Local feedback** is an independent option on a desktop mapper or audio output, including base tables. Advertise `STREAMING_LOCAL_FEEDBACK_SOURCE` and export `streaming_poll_local_feedback_v1` with the `StreamingPollLocalFeedbackV1` signature and C linkage. After a focused input poll or an accepted audio block, return 1 to propose a pulse of 1–250 ms on the selected controller. Only the latest pending request is retained. Focus, expiry and host rumble can suppress it. A packaged controller receives `STREAMING_LOCAL_MOTORS`. Signal analysis and effect selection belong to the provider.

### GameStream compatibility

The existing `--channels` presets select mono, stereo, 5.1 and 7.1. Use `--channel-mask=0x33` for a four-position layout, for example. Launch and RTSP use the same mask. The pinned common-c transport has eight mapping entries and currently requests 48 kHz. The peer must support the chosen layout. The linked device must support the output format. The portable worker reads the negotiated count, rate, mapping and concealment duration. It sizes decoding storage from the codec maximum and forwards the actual decoded frame count for each packet. The separate Linux `--audio` compatibility worker remains stereo. These compatibility settings have no effect on `data-stream-v1`.

Matching overlay roles in one selected image can share bounded state. Independent worker libraries use approved messages, [selected continuations](../sdk/runtime/sandbox-providers.md#cooperation-and-timing) or explicit viewer requests. Cross-process pointers and shared files are unavailable.

## Case map

The original [trusted package](core-plugins.md) feasibility review counted 38 implementable cases and none through the [repository installer](plugins.md#trust-and-execution) alone. That review assumed direct device and native library access. It does not establish isolated parity.

The earlier audit found 20 complete paths, 17 partial paths and one blocked workflow. The numbers follow the original [38 Extend rows](client-forks.md). Each row is assessed separately. A provider may supply a launcher, several cooperating modules, its own libraries and device access. It may use the documented backend commands, declarations and exported C interfaces. It cannot use private client symbols, take pairing keys, patch the transport, replace a part the case requires keeping or require a new peer dialect to make a missing operation work.

* **Yes** means a provider can implement the catalog behavior on the indicated path with a compatible peer and platform. This is a feasibility judgment. It does not certify a plugin or an entire fork.
* The [verification notes](#evidence-and-limits) distinguish observations of the built client from tests that supply synthetic callback inputs. A compatible host, platform and device remain prerequisites where indicated.

The SDK’s [slot rules](../sdk/plugins/src/plugins/packaged.rs) determine which providers can run together. The [plugin manager](plugin-protocol.md) reports competing claims and records the user’s choice. A replacement scene can call the [Qt bridge](../sdk/client/qt/client.h) before playback. Its one backend child is busy during playback. Connected calls and messages then belong to the [session worker](../sdk/runtime/src/session/wire.rs). A provider that wants a separate launcher to control its live module must arrange its own communication.

### Library, launch and session selection

[Original launch cases](client-forks.md#library-and-launch) · [Session cases](client-forks.md#pairing-and-sessions) · [Field validation](../sdk/plugins/src/plugins/client_protocol.rs) · [Selection and echo](../sdk/plugins/src/plugins/client_protocol/extensions.rs)

| # | Case | Verdict | Public path and limits |
| ---: | --- | --- | --- |
| 1 | Display fallback | Yes | Read driver and HDR flags from `serverFields()`, explain fallback and gate the saved request with `requires`. The UI sees a snapshot. If flags change during preflight it gets no per-field omission reason. |
| 2 | Permission and capability masks | Yes | Read `Permission`, `UmbraCaps` and other declared scalars from authenticated server info. Parse versions and masks in the launcher. The host still enforces permissions. |
| 3 | Monitor picker | Yes | Read `vibebeam/monitors` and bind the exact brace-delimited device ID through an opaque parameter. The [host](https://github.com/nyteghost/vibebeam/blob/3e31063bcc0c69453e06e7745051043e5499d246/src/nvhttp.cpp#L3371-L3379) receives the original text after URL decoding. |
| 4 | App UUID | Yes | Set `app_uuid` to `UUID`. The [fresh app lookup](../sdk/runtime/src/session.rs) rejects ambiguous numeric IDs and missing or duplicate UUIDs. It appends the matched token alongside `appid`. |
| 5 | Fractional refresh | Yes | The launcher supplies `refresh_millihz` for the [fractional mode](https://github.com/PreceptorOfMagic/Eclipse/blob/2bbfda83298b385a841d5aa7f97ca5e681a4b990/core/libgamestream/src/client.c#L492-L505), its own launch hints and a per-start integer `x-ml-video.clientRefreshRateUhz`. It owns measurement, qualification and conversion. |
| 6 | Successful start with warning | Yes | Project `clientWarning` and `clientWarningMessage` after [verified start](../sdk/runtime/src/control.rs). The launcher can handle [startFields](../sdk/client/qt/client.h) before playback. Invalid optional fields can be omitted. |
| 7 | Resume a specific run | Yes | Reject the [absent-run sentinel](https://github.com/dcatcher9/moonlight-android/blob/dc086417452ba7376c421737189ee58fcfe2b2be/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L509-L532) in the declaration and require an issued instance on launch. A stamp binds host, app and run on resume. The host must still compare the instance atomically. |
| 8 | Hestia prepared session | Yes | Declare paired preparation and release at [base port plus one](https://github.com/Open-Pantheon/hestia/blob/b52eb8f99db2d8ff5945c78c4c373f4842fa18e2/crates/hestia-nvhttp/src/client.rs#L87-L94). The provider checks [success and session ID](https://github.com/Open-Pantheon/hestia/blob/b52eb8f99db2d8ff5945c78c4c373f4842fa18e2/crates/hestia-api/src/lib.rs#L133-L145) before launch. It may refuse without cleanup or abort with cleanup. Core retains the [lease](../sdk/runtime/src/control/routes.rs) through teardown. This needs a service using the same paired identity and pin. |
| 9 | Handoff and suspend | Yes | Read session status, POST continue, suspend or resume and check the reply. Refresh the library and request ordinary resume only after confirmed handoff. The host owns interruption and authorization. |

### Paired services

[Original cases](client-forks.md#paired-services) · [Route declarations](../sdk/plugins/src/routes.rs) · [Paired calls](../sdk/runtime/src/control/routes.rs) · [HTTPS response handling](../sdk/runtime/src/control.rs)

The paired client handles authentication and route grants. Use the separate streaming command for large entities. The session worker supplies the buffer capacity for a connected request, including JSON and hex. A timeout after a write leaves its outcome unknown. Recheck state before retrying.

| # | Case | Verdict | Public path and limits |
| ---: | --- | --- | --- |
| 10 | Browse and add games | Yes | Use a streamed read with `include=unadded` for the single [4 MiB library response](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native.rs#L38-L42), then submit the selected game as a JSON write. |
| 11 | Sessions and diagnostics | Yes | Separate reads can fetch active sessions, network path, hardware metrics and a bounded log tail. A provider can parse, filter and poll. Visibility grants no control. |
| 12 | Profile sync | Yes | Pass `if_match` on writes, read ETag and [the conflict revision](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/hub.rs#L94-L104) from a declared response header, and revalidate a snapshot with `if_none_match` and 304. |
| 13 | Clipboard | Yes | Ordinary operations handle text. A streamed operation transfers a [64 MiB image](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/clipboard_image.rs#L16-L21) in one entity. Native clipboard access, encoding and loop prevention stay in the provider. |
| 14 | File transfer | Yes | Stream [one POST](https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/backend/nvhttp.cpp#L1023-L1097) for a 512 MiB file. The other variant can declare [origin, offset and digest headers](https://github.com/silverpoetry/moonlight-qt/blob/933e41a9c09033ae61d9b64a0f6c220b08147a5f/app/backend/nvhttp.cpp#L881-L925) and range parameters. The provider validates the receipt and owns local files. |
| 15 | Virtual display mode | Yes | Send width, height and rate as JSON to the declared resolution operation. Read the host decision. Changing the encoded stream size may still require a restart. |
| 16 | Reversible trial | Yes | Read the diagnosis, submit a change, retain the returned trial ID and include it in the undo request. The peer must validate the stream and own rollback. |
| 17 | Remote recording | Yes | Declare a longer socket read timeout for the [120-second peer operation](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/native_dvr.rs#L15-L20). The provider interprets the returned recording receipt and owns retries. |

### Stream negotiation and feedback

[Original cases](client-forks.md#stream-negotiation-and-feedback) · [Offer and ID rules](../sdk/plugins/src/negotiation.rs) · [Control transport](../sdk/runtime/src/session/extended/control.rs) · [Public observations](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/session_hooks.h)

Incoming control and samples have separate capacity. A slow callback or connected HTTPS request can still exhaust a queue. A gap signals dropped input. Send results bypass these queues and confirm local acceptance only. The peer supplies any application-level acknowledgement.

| # | Case | Verdict | Public path and limits |
| ---: | --- | --- | --- |
| 18 | OnePlay adaptive bitrate | Yes | Negotiate the feature bit, adaptive flag and floor. Compute [reports](https://github.com/OnePlay-Internet/moonlight-common-c/blob/fb918cd556cd49a22f4acf78a58372201e5f0128/src/AbrReport.c#L258-L278) from arrivals and cumulative block, datagram, frame, IDR, invalidation and decoder facts. Declare an exact 72-byte [unsequenced send](https://github.com/OnePlay-Internet/moonlight-common-c/blob/fb918cd556cd49a22f4acf78a58372201e5f0128/src/ControlStream.c#L1559-L1564). A sample gap can still interrupt a provider’s timing window. |
| 19 | Manual live bitrate | Yes | A provider can read live status, echo Nova's session ID and generation in a JSON write, handle 409 and read the applied value. It can also declare the legacy bitrate GET as a write. Only a peer that checks the generation can exclude a same-app restart during a write. |
| 20 | Live adaptation | Yes | Use frame sequence, decode duration and RTT for [frame-based control](https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/Game.kt#L3143-L3154). Use cumulative packet, invalid, late, reordered and FEC counts for [packet feedback](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/http/foundation.rs#L100-L119). The provider decides when to request a change. |
| 21 | FEC summaries | Yes | Subtract successive terminal block totals, select the signed answer and send the summary. `priority` and `unless` let a provider resolve the [overlapping timing offer](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/handshake.rs#L636-L654) once per connection. |
| 22 | Presentation phase | Yes | Correlate actual present-call time, submission and measured [DXGI](../sdk/runtime/native/dxgi.c) or [Wayland](../sdk/runtime/native/wayland_feedback.c) feedback by ID. Clear the estimator on disjoint or gap. An admitted [phase channel](https://github.com/Koloses/Solarflare/blob/48ae555e73428926ae4be234f15513967a839397/src/stream.cpp#L53-L55) can claim the shared ID with higher `priority`. A refresh reference alone is insufficient. |
| 23 | Advertised commands | Yes | Read the ordered list with an explicit limit and handle overflow. Encode the selected index on the [dedicated ordering group](https://github.com/ClassicOldSong/moonlight-common-c/blob/c999436858471dfefa7617af3b7dc03ec1644ce4/src/ControlStream.c#L2054-L2064). The worker [rechecks the list](../sdk/runtime/src/control/routes.rs) before queueing. The peer authorizes the command. |
| 24 | Party mixer | Yes | Use `PartyAudioVersion`, `rlPartyAudio` and a reliable bidirectional [message](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/core/src/party_audio.rs#L20-L38). Membership combines [repeated control lists](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/describe/tests.rs#L61-L71). The provider owns mix state and throttling. |
| 25 | Remote cursor | Yes | Declare sequenced motion and reliable ownership on separate groups under [one message ID](https://github.com/RootBloader/moonlight-common-c/blob/764d83d16adcb775d806814779f1bea67c62c941/src/ControlStream.c#L1797-L1812) using two variants. Receive positions or shapes in the base binding. A filter draws cached shapes and a mapper controls local pointer visibility. |
| 26 | H.264 level | Yes | Package `max_h264_level: 31` for a decoder with that fixed ceiling. Only H.264 receives the reserved attribute. It is a package constraint, with no runtime decoder query. |

### Picture, sound and input

[Media cases](client-forks.md#picture-and-sound) · [Input cases](client-forks.md#input) · [Base media ABI](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/media_provider.h) · [Optional provider callbacks](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_extensions.h)

Planar operations below keep the stock presenter on a CPU-accessible path. [Linux PyroWave Vulkan](../sdk/runtime/src/video.rs) uses synchronous transfers for a [native CPU filter](../sdk/runtime/src/video/layers.rs). A module may bring its own OS device library. The public mapper receives focused SDL events and polls, without a native window handle.

| # | Case | Verdict | Public path and limits |
| ---: | --- | --- | --- |
| 27 | Additional pictures | Yes | A filter retains history, chooses [presentation offsets](../sdk/runtime/src/video.rs) in `schedule` and renders each requested index in `extra`. `submitted` reports admission. Cadence and interpolation belong to the provider. The presenter may skip opportunities. |
| 28 | Pan and zoom | Yes | Draw the crop and letterbox, return normalized source and destination rectangles, and handle gestures in a cooperating mapper. The [accepted viewport](../sdk/runtime/src/video.rs) maps absolute pointer and contact coordinates. Relative movement is provider policy. |
| 29 | Recording alongside stock decode | Yes | Enable `units`, copy [accepted encoded video](../sdk/runtime/src/session.rs) with RTP and keyframe information, mux asynchronously and recover at a keyframe after a gap. The cited writer records video. This supplies neither an encoded audio track nor lossless delivery. |
| 30 | Played audio clock | Yes | A replacement output can report played position, rate, time and discontinuity. The [child bridge](../sdk/runtime/src/local_audio.rs) translates timestamps for the session observer. The stock sink does not publish a hardware playhead. |
| 31 | Delayed drag and gyro mouse | Yes | Use [focused polls](../sdk/runtime/src/desktop.rs) for timers and a provider-owned sensor. Emit ordinary validated button or motion reports and discard pending work on reset. |
| 32 | Monitor chord | Yes | The [mapper](../sdk/runtime/src/desktop/provider.rs) accepts 16 reports. Send four downs, then use a later focused poll for the four releases after the fork's 50 ms hold. No blocking sleep on the viewer thread is needed. |
| 33 | Touch and pen | Yes | A device-aware adapter can supply tool, pressure, hover, tilt and rotation, then emit [validated contacts](../sdk/runtime/src/desktop/provider.rs). Core maps positions and cancels on release. Stock SDL2 alone provides finger events and pressure. An adapter needs its own stylus input to reproduce Pencil behavior. |
| 34 | Pad telemetry | Yes | Legacy V2 supports primary motion, touch and effects plus additional `battery_at` readings. Snapshot providers can use approved per-device telemetry and feedback vetoes. Arrival, active mask, focus release and state delivery stay in the [input route](../sdk/runtime/src/input.rs). |
| 35 | Rumble and waveform fallback | Yes | The primary source can opt into motors, triggers and length-delimited feedback. The pinned controller waveform protocol currently carries up to 960 bytes of stereo PCM. Its [feedback mailbox](../sdk/runtime/src/input/feedback.rs) delivers resets on selection changes and overflow. The provider handles synthesis and silence. |
| 36 | Audio-driven vibration | Yes | Analyze PCM in an output provider and propose a pulse through the independent local feedback export. No audio clock callback is needed. The [focused owner](../sdk/runtime/src/input/feedback.rs) can arbitrate expiry and host rumble. The linked [SDL route](../sdk/runtime/native/dualsense/feedback.cpp) requires a selected rumble-capable device. |
| 37 | Steam Controller attributes and haptics | Yes | A primary family-4 source can declare `LI_CCAP_STEAM_ATTRIBUTES` and write its native descriptor into the [transport-sized buffer](../sdk/runtime/native/transport.c) supplied to `attributes`. It can receive [device haptic reports](../sdk/runtime/native/transport.c). Device settings writes are outside this case. |
| 38 | In-view controls | Yes | Draw and repaint a planar layer on idle, map focused hits to keys or a bounded contribution to the current primary pad, and invoke existing [window and grab actions](https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/streaming/shortcutmenu.cpp#L450-L461). The provider owns bindings and layout. |


### Evidence and limits

Run `cargo build --workspace --locked --offline` and `python3 scripts/test-sdk-cases.py` from the checkout on Linux with X11 or Xvfb. The [consumer suite](../scripts/test-sdk-cases.py) uses disposable profiles and provider packages, a local mutual-TLS peer and the public commands. Its C modules include the public headers and link without private client symbols. The suite checks that all 38 case numbers are accounted for. The verdicts concern what a plugin can implement.

| Cases | What was exercised |
| --- | --- |
| 1–9 | The built backend projected host and app data and sent the selected values. The client rejected stale or zero selections before resume. An invalid issued instance stopped startup. The provider rejected two HTTP 200 preparation replies before launch. An accepted lease triggered cleanup after an intentional RTSP failure. |
| 10–17, 19 | Real HTTPS requests covered a 4 MiB document, 64 MiB in each direction, single 512 MiB and 1,026 MiB uploads, header projection, 409 and 304, trial and undo, session and bitrate payloads, and a six-second delay under a declared 120-second read timeout. The binary bodies were test data. |
| 18, 20–26 | The peer verified the same four-channel speaker mask at launch and in ANNOUNCE. It also recorded signed values, repeated-list matches, priority between two competing offers and native timing, and H.264 level. The peer deliberately stops before PLAY. A [standalone driver](../sdk/runtime/native/tests/sdk_callbacks.c) supplies post-connect facts to the [public module](../sdk/runtime/native/tests/provider_extensions.c) and checks its proposals and results. |
| 27–38 | The executable validates all five external tables, rejects stale layouts and polls a controller package with absent or invalid telemetry and a malformed descriptor. The standalone driver checks two non-midpoint frame proposals, idle repaint, viewport mapping, focused input, independent clock and feedback sources, controller indices and native descriptor size using synthetic inputs. |

The [standalone stream suite](../scripts/test-sdk-streams.py) runs without a paired profile. It verifies byte-for-byte delivery of 12-channel 192 kHz float data, a synthetic 300-channel 768 kHz format and an unclocked custom stream. It also checks rejection, incomplete input, metadata and records larger than the working buffer. These tests use a file-backed consumer and make no claim about device playback.

Separate integration checks exercise the [worker](../sdk/runtime/src/session/wire.rs), the [input route](../sdk/runtime/src/input.rs), [presentation admission](../sdk/runtime/src/video.rs), the [Qt bridge](../ui/windows/tests/test_library_bridge.cpp) and [media substitutions](../scripts/test-media-providers.py). The worker test injects observations, checks actual paired list revalidation and substitutes the final send. These checks leave live encrypted message exchange, hardware timing, physical input, Windows playback and interoperability with each fork unverified.
