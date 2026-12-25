# Client protocol providers

To replace discovery, authentication and streaming together, see [streaming protocols](../sdk/runtime/stream-providers.md).

Use the optional `client-protocol/1` [package slot](core-plugins.md) when a paired GameStream host understands additional fields on an existing operation. The package supplies the field names and preference schema. The GameStream providers retain pairing, the selected PC, app, action, transport and connection lifetime. A repository plugin cannot install this binding.

## Packaging

Place [client-protocol.json](../sdk/client/examples/providers/client-protocol.json) and [core.client-protocol.example.json](../sdk/client/examples/providers/core.client-protocol.example.json) in `core-plugins/` beside the backend. Use your own provider ID for distribution. The artifact filename must be the ID followed by `.json`. The limits are 64 KiB for the binding and 16 KiB for the data file. The [example commands](../examples/providers/README.md#add-paired-host-preferences) use a disposable package.

The binding uses ordinary [portable settings](plugin-protocol.md#portable-plugin-settings). The example requests no additional outgoing fields until the user changes a preference. Settings apply across PCs. Each invocation reads the binding and preferences once. Removing the binding restores stock behavior on the next invocation. A malformed explicit selection fails the dependent operation before sending it.

## Data file

All properties are optional. Omit unused properties. Unknown properties are invalid. Field names start with an ASCII letter and contain at most 64 ASCII letters, digits, underscores or hyphens. Video attributes have a separate prefix. XML names are case sensitive. Tsuki reads direct, unqualified children with a single text value.

| Property | What the package can declare |
| --- | --- |
| `extensions` | [Public metadata, per-invocation values, identity checks, scoped paired operations and negotiated transport](sdk-extensions.md). |
| `query` | Up to 16 objects with `on` (`applist`, `launch` or `resume`), `field` and `setting`. One key per operation ignoring case. The viewer uses the same list preferences to recheck app membership. |
| `app_fields` | Up to 16 distinct extra child names on each app. Each becomes an ordered array of one to eight strings in `game.fields`. Leading zeroes and repeats survive. |
| `artwork_revision` | One distinct child name for an opaque `game.artworkRevision`. The launcher hashes it into the authenticated app’s cache key and discards superseded downloads. Previous revisions can remain on disk. |
| `cancel` | One object with `advertisement` and `field`. On an explicit quit the backend copies the freshly checked running app ID into this field. The advertisement must occur once with a positive decimal u32 version. Missing or ambiguous support stops quit. |
| `announce` | Up to four objects with `field` and `setting`. Only nonnegative integer settings qualify. Each distinct name starts with `x-ml-video.` followed by a field name, with 64 bytes total. The pinned transport emits decimal values at ANNOUNCE on Sunshine connections outside PyroWave. |

For `query` and `announce`, an optional `omit` skips the field when the effective setting equals that typed value. A boolean query becomes `1` or `0`, an integer becomes decimal, and each choice must be a single URL token of 1–64 ASCII letters, digits or `._~-`. Use a choice with `"omit":"auto"` to keep explicit `"0"` distinct from no preference. A query can also list up to four `requires` names. Each must occur once as `1` or `true` in the freshly authenticated server info for that request. The backend skips that field when any check fails.

App values use the existing plain-text rules with a 256-byte limit. A malformed or oversized group drops that group. Ambiguous revisions are ignored. The optional JSON payload on a [v3 library row](../ui/windows/README.md) is omitted above 4 KiB. Older row formats stay unchanged. Render these values as plain text. Use the normal app ID for selection and launch.

## Several files

Each plugin can bring its own file as `client-protocol.<name>.json` with the ID `core.client-protocol.<name>`. The backend merges them for each request. Limits apply per file.

* Settings stay separate, even if two plugins use the same key.
* Equal declarations are shared. Two plugins can read the same host field or name the same operation. For a shared list the larger limit applies.
* A different use of the same query key, announce field, operation name, message ID at one priority, feature bit or artwork revision is a clash. The user [picks one of the two files](core-plugins.md#run-several-plugins-together). The other one is left out whole. Until then neither is used, unless one of them is the plain `client-protocol.json`.
* A file can [support](core-plugins.md#support-another-plugin) another one in its binding. Then its query, announce, parameter and artwork declarations replace the shared ones, and the rest of both files stays. Checks, operations and messages are never replaced.
* A file with `cancel`, `check_prepare`, `instance` or `app_uuid` is never left out before the user picks. Until then the request fails before anything is sent and names the plugin.
* `core.session-hooks.<name>` belongs to `core.client-protocol.<name>`. It gets only the messages, samples and polling interval of that file. A hook without a file of that name sees everything.

## Conditional quit

For a peer that requires a conditional quit, a package can add the following declaration to its data file.

```json
{"cancel":{"advertisement":"PyroshineConditionalCancel","field":"expectedAppId"}}
```

This makes the guard mandatory for **every** quit with this package. The normal host and app checks and any native paired-session guard still apply. The peer must compare the ID when executing the request. An ID cannot distinguish two successive runs of the same app.

The [validator](../sdk/plugins/src/plugins/client_protocol.rs) reserves core request keys and transport attributes. A package can declare relative operations on the selected paired PC. The caller must name a declared operation. A declaration alone initiates no request. Pairing material, destinations, raw SDP and transport keys remain private. The [extended RTSP provider](../sdk/runtime/src/session/extended/rtsp.rs) writes these attributes for compatible sessions. The stock transport uses the unmodified common-c API.

## Fork checks

The [client fork feature catalog](client-forks.md) covers the full client path and links the [38-case implementation map](sdk-extensions.md#case-map). See [paired operations](sdk-extensions.md#paired-operations) for service ports, prepare decisions, public headers and the binary transfer command. The [SDK consumer test](../scripts/test-sdk-cases.py) exercises these declarations against a disposable paired peer.

These are source comparisons and local fixture checks. Each row describes the part a provider can implement. The linked projects supply examples of the behavior, with their product choices kept outside Tsuki.

| Evidence | Client boundary |
| --- | --- |
| [Ares app IDs](https://github.com/d3adb5/ares/blob/ca6564ca154572b624b1e37bf8fc66fcb9dedff0/src/nvhttp.cpp#L1377-L1392), [Athena reader](https://github.com/d3adb5/athena/blob/bbf7f8cee5ac1cc2723370459522cf7fb36256f9/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L887-L903) and [Pyrolight repeated sources](https://github.com/karsyboy/Pyrolight/blob/d705bc1d4949b3fec8b1409c9bc27cb9a42fea79/app/backend/nvhttp.cpp#L383-L388) | Project extra app fields. A replacement launcher owns sorting, labels and grouping. |
| [VipleStream list request](https://github.com/finaltwinsen/VipleStream/blob/a2d36efbc316fd80f4341c4a077b8175a88babc3/moonlight-qt/app/backend/nvhttp.cpp#L333-L401) and [host filter](https://github.com/finaltwinsen/VipleStream/blob/a2d36efbc316fd80f4341c4a077b8175a88babc3/Sunshine/src/nvhttp.cpp#L2032-L2048) | An optional boolean can filter both the displayed list and launch preflight. |
| [Qt display checks](https://github.com/alantian/moonlight-qt/blob/27d62ee054d09297191eb594fe99c407a62a88de/app/streaming/session.cpp#L1862-L1895), [Athena preferences](https://github.com/d3adb5/athena/blob/bbf7f8cee5ac1cc2723370459522cf7fb36256f9/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java#L1036-L1044) | Gate launch choices on fresh capabilities. Declare resume separately when the receiver accepts the same preferences. |
| [Vibepollo revision](https://github.com/Nonary/Vibepollo/blob/227cd5ef792e80fdbaf23a281bd705a392ad67be/src/nvhttp.cpp#L4753-L4757) and [Qt reader](https://github.com/alantian/moonlight-qt/blob/27d62ee054d09297191eb594fe99c407a62a88de/app/backend/nvhttp.cpp#L602-L604) | Refresh only the changed cover under the same app identity. |
| [Pyrolight quit](https://github.com/karsyboy/Pyrolight/blob/d705bc1d4949b3fec8b1409c9bc27cb9a42fea79/app/backend/nvhttp.cpp#L276-L306) and [host comparison](https://github.com/karsyboy/pyroshine/blob/9aaae52aecc4f43d00cc440100a6f9697bfd7105/moonshine-core/src/session/manager.rs#L1055-L1069) | Bind the checked ID to a declared cancel field. No unguarded retry. |
| [Sender](https://github.com/MoreOrLessSoftware/moonlight-common-c/blob/4be141740d8540df58e9ebf0cb2f02289ea8d8dc/src/SdpGenerator.c#L392-L402) and [receiver](https://github.com/MoreOrLessSoftware/Sunshine/blob/23bf2d827a74c11237c0b938b2e355814d8f2f81/src/rtsp.cpp#L1304-L1360) for FEC and send rate | Static numeric preferences fit ANNOUNCE. [Nightjar’s negotiated feedback](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/protocol/client/src/rtsp/handshake.rs#L640-L655) uses a DESCRIBE gate and live control messages. A package can declare both in `extensions.transport`. |
| [Qt pacing](https://github.com/Nonary/moonlight-qt/blob/61cff94a0af7d3f2db7cb8819cba5f15e8619156/app/streaming/video/ffmpeg-renderers/pacer/vrrpacingworker.cpp#L509-L537) and [V+ decode timing](https://github.com/qiin2333/moonlight-vplus/blob/01639b1a78df813ff6cd2cfb382431b366a80826/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.kt#L1980-L2009) | A [renderer](core-plugins.md#native-media-providers) can measure decode duration from the optional output timestamp. It owns history and scheduling. |
| [Vibelight battery](https://github.com/nyteghost/vibelight/blob/7e4a224a9c89d3243e3b316bd0443f3bc85ced92/app/streaming/input/steamcontroller/steamcontrollerhost.cpp#L329-L354) and [Nightjar controller routing](https://github.com/RamazanKara/nightjar/blob/f657c7e8c251bcbdea20ae65342a379521f1bf9b/app/src/main/java/com/limelight/binding/input/ControllerUsbRouter.java#L586-L621) | Optional primary battery state feeds the existing input route. The extended source table also accepts touch and motion. Linux and Windows face-button swaps fit the [managed mapping operation](plugins.md). |

## Verification on Linux

Run `cargo test --manifest-path sdk/plugins/Cargo.toml --locked --offline --lib -- client_protocol:: routes:: negotiation::` for package choices, field validation, routes and transport offers. Run `cargo test --manifest-path sdk/runtime/Cargo.toml --workspace --locked --offline` for paired launch and resume, RTSP through ANNOUNCE and input routing. Run the [paired fixture](../scripts/test-client-protocol.py) against a debug build and `python3 scripts/test-media-providers.py target/debug/moonlight-7` for native compatibility. These use local peers, dummy media or a recorded clip. They do not establish live playback, hardware timing or compatibility with every version of a fork.
