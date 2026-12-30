# Package-owned core plugins

## Choosing the execution mode

On Linux and Windows, Tsuki runs stock policies in one [SDK User worker](decisions/0008-plugin-sandbox.md) per backend session by default. The client handles devices, networking and display. The launcher renders its stock scene using a layout supplied by its companion. External media libraries, a selected pacing provider and an external launcher scene use [separate workers](decisions/0008-plugin-sandbox.md#third-party-core-plugins). Other platforms use native mode.

Leave **Sandbox core plugins** enabled when adding a supported third-party binding and its matching library or scene to `core-plugins/`. Restart Tsuki after changing the package. If a provider competes with a stock provider, choose it under **Settings → Plugins → Core**.

To run trusted code with direct access to the client, clear **Settings → Diagnostics → Sandbox core plugins** and restart. Package code then runs with full client access. To select native mode for a single direct backend command, set `STREAMING_CORE_SANDBOX=off` in its environment. This choice leaves [unsigned local filters](plugins.md#local-filters) isolated.

Core bindings can omit `privileges` or declare `"privileges":{"level":"user","required":[],"optional":[]}`. Requests for elevation or extra operations, including optional ones, are rejected. The SDK [callback policy](../sdk/runtime/src/plugins/authority.rs) checks which command may invoke each role. Its worker sandbox separately enforces process isolation.

## Repository plugin channels

In Plugins, switch the channel on an available or installed plugin. Stable
is the default. Pre-Release also admits newer SemVer previews such as
`1.2.0-rc.1`. Changing back keeps the installed version until a newer stable
version is available. Each choice is scoped to the repository and plugin ID.
Tsuki application notifications and the shared core module channel are separate.

A signed catalog can contain one stable version and one preview per plugin ID.
The example publisher reads `module.stream` and `pre-release.stream` respectively from
the plugin directory. Clients predating channel selection reject duplicate IDs.

## Updating a core module

Open **Settings → About → Core module updates**. Check all configured
sources or choose a module to inspect, update or roll back. Automatic checks
are off by default. [Tsuki-Modules](https://github.com/Nonary/Tsuki-Modules)
checks main daily for Pre-Release. Maintainers manually promote a tested Pre-Release to Stable. Notify-only and installation
modes check GitHub every four hours or custom feeds every six hours
while the launcher is open. See the [shared updater guide](../sdk/modules/README.md#core-module-self-updater)
for feed provisioning, schedule and batch CLI commands.

When a signed protocol update adds an outbound request, Tsuki keeps the
current version selected. Select the module and choose **Approve and update**
to allow the change. The approval covers that offer. Future versions that
keep or remove the same routes can update normally. If there is no previous
signed selection, the first outbound declaration needs review.

Tsuki remembers playback access for the same sandbox plugin image, paired
PC, game and request. Use **Reset remembered playback approvals** here to
clear those choices. A different image or request can prompt again.
Actions such as disconnecting or ending a game still ask each time.

Use `tsuki modules list` in the installed package. For components outside the built-in feeds, such as the HUD, configure a dedicated
publisher for each ID using the [Streaming SDK guide](../sdk/modules/README.md).
The [playback input policy](../sdk/modules/client/input/README.md),
[launcher navigation](../sdk/client/qt/README.md), [statistics HUD](../sdk/modules/hud/README.md)
and launcher scene each have independent versions and rollback history.

```sh
tsuki modules check client.video.hud
tsuki modules update client.video.hud
tsuki modules status client.video.hud
tsuki demo-video --stats
tsuki modules rollback client.video.hud
```

Reopen the player after rollback. A new launcher process can pick up
`client.launcher.input`. The external `core.launcher-ui` resource requires
native mode. Updating a native library or RCC does not replace a policy or
scene compiled into the application. The launcher keeps
the recovery editor, focus handling and saved user preferences. The UI resource
can change the defaults for unset preferences. A replacement scene must use
the installed Qt bridge. Keep the bundled RCC and its versioned binding in place.

## Package bindings

Each **slot** is a versioned operation. A distributor selects its implementation by shipping a binding and its artifact together. In native mode a DLL, shared object or QML scene runs with the privileges of the application. Use a package writable only by trusted users. A [repository](plugins.md) can supply signed data for a reviewed operation. It cannot select or install executable providers.

[Build a working filter and swap the UI](../examples/providers/README.md) without changing the host. All providers can declare [portable settings](plugin-protocol.md#portable-plugin-settings). The backend owns validation and storage, so a different UI can render the same controls or delegate to the host editor.

| Contract | Binding in `core-plugins/` | ID family | Default when absent |
| --- | --- | --- | --- |
| `launcher-ui/1` | `launcher-ui.json` | `core.launcher-ui` | The recovery window offers Diagnostics. The standalone settings window still works. |
| [`host-provider/1`](../sdk/runtime/stream-providers.md) | `host-provider.json` | `core.host-provider` | Linked GameStream discovery, pairing, library and authorization |
| [`session-provider/1`](../sdk/runtime/stream-providers.md) | `session-provider.json` | `core.session-provider` | Linked GameStream negotiation and transport |
| [`client-protocol/1`](client-protocol.md) | `client-protocol.json` | `core.client-protocol` | Standard paired requests, library rows and stream negotiation |
| [`session-hooks/1`](sdk-extensions.md#stream-callbacks) | `session-hooks.json` | `core.session-hooks` | No extension worker or extra observations |
| `video-pacing/1` | `video-pacing.json` | `core.vrr` | Standard presentation without policy pacing |
| `video-decode/1` | `video-decode.json` | `core.video-decode` | Linked decoder selected by codec and policy |
| `video-render/1` | `video-render.json` | `core.video-render` | DXGI on Windows, SDL or PyroWave Vulkan on Linux |
| `video-filter/1` | `video-filter.json` | `core.video-filter` | No extra filter following the selected post-process operation |
| `video-repair/1` | `video-repair.json` | `core.video-repair` | No reconstruction. Requires a built-in renderer when enabled (DXGI on Windows, Vulkan for Linux PyroWave, SDL OpenGL for other Linux codecs). |
| [`video-source/1`](draw-plugins.md#add-a-second-picture) | `video-source.json` | `core.video-source` | No extra images for draw plugins |
| [`video-draw/1`](draw-plugins.md) | `video-draw.json` | `core.video-draw` | Nothing drawn between the picture and the HUD. Requires built-in DXGI, SDL OpenGL or PyroWave Vulkan. |
| `controller-source/1` | `controller-source.json` | `core.controller-source` | Mapped SDL gamepads on Linux and Windows, with Windows XInput fallback |
| `desktop-input/1` | `desktop-input.json` | `core.desktop-input` | Linked keyboard, mouse and touch mapping |
| `audio-output/1` | `audio-output.json` | `core.audio-output` | Existing audio worker output |
| [`data-output/1`](sdk-extensions.md#provider-defined-streams) | `data-output.json` | `core.data-output` | No standalone byte consumer |

All but three of these contracts can hold [several plugins](#run-several-plugins-together).

Select both streaming providers together. The viewer lends the session provider [`stream-io/1`](../sdk/runtime/stream-providers.md#stream-io) during callbacks. It needs no binding. The `client-protocol/1` and `session-hooks/1` extensions apply to GameStream.

The launcher reads `core-plugins/` beside the Qt executable. The other slots live beside the backend. On Windows the launcher directory is `UI/` under the package root. The launcher artifact uses `.rcc`, client protocol uses `.json`, and native pacing and media providers use the platform extension `.dll`, `.so` or `.dylib`. Use the exact ID as the filename stem, with no `lib` prefix.

A UTF-8 JSON binding includes `contract`, `id`, a plain-text `name`, an optional implementation `version` (SemVer) and optional `settings`. The limit is 4 KiB for launcher and pacing bindings and 64 KiB for each other slot.

```json
{"contract":"launcher-ui/1","id":"core.launcher-ui.compact","version":"1.0.0","name":"Compact launcher"}
```

The implementation release is separate from the `/1` contract revision. Older bindings without a version still load; the inventory shows “Version not reported”.

To substitute another implementation, ship it in the same slot directory with
the same contract, change the binding, and start a new viewer or launcher. Use
the ID family or append dot-separated, lowercase `[a-z][a-z0-9-]*` components
(up to 64 characters for the whole ID). The host derives the filename from the
ID and slot. A source URL identifies a release and never supplies a library path.
For example `core.launcher-ui.compact` selects `core.launcher-ui.compact.rcc`.
Neither host scans downloaded modules or takes a provider path from the host PC
being streamed. A running instance keeps the provider it opened.

An operator can separately pin [signed module updates](https://github.com/Nonary/Streaming-SDK/tree/main/modules)
for any versioned binding, the linked defaults with matching native provider contracts,
Linux FFmpeg decoding and keyboard mapping. The modular Linux build groups FFmpeg and PyroWave in `client.video.decoder` and puts presentation in `client.video.renderer`. It adds `client.network.transport`, `client.video.pacing` and `client.video.repair`.
`client.audio.output` updates the output shared by both workers. `client.input.devices` updates keyboard mapping, desktop and controller providers together. `client.device.redirection` governs clipboard paste limits.
Provider bindings still use their established IDs such as `core.vrr`. Use the update ID for downloads.
Use `tsuki modules list` for ID, contract, target and bundled version.
Update the owner of a shared library to switch all its bindings together.
A first native replacement of linked GameStream requires both halves before activation.
Run `python3 -B scripts/test-module-updates.py target/debug/tsuki` on Linux
to check linked IDs. Add `--qt PATH` for a Qt build with the launcher binding.
The package still determines the provider ID, contract and settings. With the
same absolute `STREAMING_MODULES` configuration as the viewer, use
`tsuki modules check client.video.pacing`, then `tsuki modules update client.video.pacing`.
In native mode a new viewer process picks up the verified library. Use
`tsuki modules rollback client.video.pacing` to select the previous version.

### Verify updates in a temporary profile

Use a trusted test build of Tsuki, OpenSSL and a private directory. The
[worker builder](../sdk/client/qt/tests/build-stock.py) uses the SDK release
toolchain and the app's channel list. It generates unsigned worker images.
The [update test](../scripts/test-worker-updates.py) signs them locally
with an ephemeral key, probes each selected worker and checks rollback.
On Linux, run these commands from the Tsuki source directory with Cargo
dependencies available offline.

```sh
scratch="$(mktemp -d)"
python3 -B sdk/client/qt/tests/build-stock.py "$scratch/workers"
python3 -B scripts/test-worker-updates.py /path/to/tsuki "$scratch/workers"
```

To test the isolated Qt scene as well, copy the matching
`core-plugins/core.launcher-ui.rcc` into the workers directory under
`client.launcher.ui--TARGET.bin` and add `--qt PATH` to the update test.
Use the exact target from `modules list` and a Qt build directory with the
launcher binding. The optional repeated argument
`--verify-role ROLE TEST_BINARY EXACT_TEST` runs an ignored SDK Rust test
while the temporary image is selected. For example, use `input-policy`
with the runtime test executable and
`plugins::sdk_worker::shared::media_tests::isolated_stock_close`.
The test must report that it ran against the signed worker.

For the Linux native video comparison, use a regular standalone backend,
the two release libraries and bindings installed into a scratch
`core-plugins` directory, and the SDK's 720p fixture. This test uses glibc's
loader diagnostics and a software display to compare native selection,
isolation and rollback.

```sh
bash sdk/modules/build-codecs.sh client.video.decoder "$scratch"
python3 -B sdk/runtime/tests/test-native-video-updates.py /path/to/tsuki \
    /path/to/core-plugins --decoder "$scratch/client.video.decoder.so"
```

## Run several plugins together

Install as many as you like. There is no order to set. Give each extra plugin its own binding, `<slot>.<name>.json`, with the ID `<family>.<name>`. For example `video-draw.zoom.json` binds `core.video-draw.zoom`. The plain `<slot>.json` still works beside them. Each contract holds up to 16.

Use the binding’s `claims` map to declare which operations a provider needs. An older list of claims defaults to exclusive control.

| Contract | With several plugins | Claims |
| --- | --- | --- |
| `video-draw/1` | Each has [its own layer](draw-plugins.md). | `picture.effect`, `picture.view`, `picture.place`. None by default. |
| `video-source/1` | All images are offered to all draw plugins. | None |
| `session-hooks/1` | Each has its own thread and queue. A slow one loses only its own events. | None |
| `desktop-input/1` | An event goes to the layer under it, then to the plugin that claimed it, then to the game. | `input.keys`, `input.mouse`, `input.touch`, or one key such as `input.key.F8`, by its SDL scancode name. One key wins over all keys. All three groups by default. An empty list only watches. |
| `client-protocol/1` | The [declarations merge](client-protocol.md#several-files). | Found from the declarations |
| `video-pacing/1`, `video-filter/1`, `video-decode/1`, `video-render/1`, `video-repair/1`, `controller-source/1`, `audio-output/1`, `data-output/1` | One runs by default. Pacing and filters can opt into stacking. | Contract name without `/1`. |

`launcher-ui/1`, `host-provider/1` and `session-provider/1` are part of the application package and hold exactly one.

If plugins cannot share a claim, the user picks one under **Settings → Plugins → Core**. The launcher asks only then. Until there is an answer, the plugin bound by the plain `<slot>.json` runs, or none of them. A plugin that is not picked does not run at all, except that a desktop mapper keeps its other claims. Other launchers can use [`choose`](plugin-protocol.md).

### Stack an operation

For a shared operation, each claimant must declare the same operation as `stackable`, for example `"claims":{"picture.effect":"stackable"}`. The provider starts before its consumer. Stable IDs break ties. Input mappers can pass an event onward with `STREAMING_DESKTOP_DEFAULT`. A wrapper can use the existing `streaming_support_v1` continuation. Stock VRR claims `video-pacing` exclusively.

A plugin can release one claim to a compatible direct dependency while keeping its other operations.

```json
{
  "claims": {"picture.view": "exclusive"},
  "optionalDependencies": {"https://github.com/Example/Zoom": "^2"},
  "yieldTo": {"picture.view": "https://github.com/Example/Zoom"}
}
```

When Zoom is unavailable the fallback keeps its claim. Use `dependencies` for a required provider. Only a direct dependency can supply custom API tables declared in `provides`. See [SDK dependency metadata](../sdk/plugins.md#identify-a-plugin).

### Pin packaged releases

Give each published binding a stable GitHub `source`, a semantic `version` and its full 40-character Git `commit`. Run `tsuki plugins lock` in the assembled distribution and review the JSON before placing it in `core-plugins/plugins.lock.json` beside the backend. Use `tsuki plugins lock COMMIT` only when bindings without their own revision all come from that one repository. The optional lock pins the source, version, revision and artifact digest. It does not authenticate the publisher. Regenerate it after changing the package, including when replacing older separate GPU workers with the embedded worker.

### Support another plugin

Legacy `supports` declarations apply only when none of the competing bindings uses a claim map or dependency declarations. They cannot override an explicit exclusive claim.

Your plugin can work with another one that wants the same thing. You declare it. The other author has nothing to do.

```json
{"contract":"video-filter/1","id":"core.video-filter.tint","version":"1.0.0","name":"Tint","supports":{"core.video-filter.levels":"^1.0"}}
```

Name the versions you tested, with a comma between two conditions. `^1.9` and `*` work too. A plugin without a version only matches `*`. Outside the range the user has to pick again. This works for `video-pacing/1`, `video-filter/1`, `video-draw/1`, `desktop-input/1` and `client-protocol/1`.

1. Your plugin goes in front, and all calls for the shared claim go to it.
2. Export `streaming_support_v1` from [support_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/support_provider.h) to get the other plugin's functions. Call them whenever it should take part.
3. Leave out what you do not want to change. Those calls go straight to the other plugin. The header lists a few functions that belong together.
4. The host still opens, resets and closes both. Do not pass that on.
5. If you decline, or fail later, the other one carries on alone. A crash takes down the whole viewer, as always.

A `desktop-input/1` plugin needs no export. It returns `STREAMING_DESKTOP_DEFAULT` and the event goes on to the next one. A `client-protocol/1` file has no code, so support means that [its declarations replace the shared ones](client-protocol.md#several-files).

With more than two plugins, one has to support all the others, directly or through another one. If B supports A and C supports B, they run as C, B, A. If B and C both support A but not each other, the user picks one of them and A runs behind it. A plugin can also support two that do not know each other, and then has to implement everything itself.

### Share a library, fail safely

**One library, several contracts.** Export `streaming_get_provider_v1(contract)` and add `"library":"<core ID>"` to each further binding. The parts can share state. Each keeps its own table, settings, open and close. Mind that session hooks run on another thread.

**When one fails.** A draw or source plugin that cannot load or reports an error is dropped with a warning and the stream goes on. So is a pacing or filter plugin with a supported one behind it. A broken input or session plugin still stops the affected operation as described under each contract, because running without it could send the wrong input or skip a check.

**Switch one off.** Any binding can declare a boolean `enabled` setting. While it is false the plugin is not loaded and claims nothing. A plugin bound by the plain `<slot>.json` still loads if nothing else runs for that contract, and has to read the switch itself.

These stay with the host, whatever is installed: the final Present, pairing and keys, release of held input, resource limits and settling clashes between plugins.

## Build a launcher with shared UI elements

Import `Streaming.Ui 1.0` in a trusted launcher scene. The [element catalog and gallery](ui-elements.md) show how to style 43 controls, render provider settings and package a replacement scene. Tsuki and the standalone editor share the same settings form.

A launcher can expose a **Theme** choice in its own binding. [Tsuki](../ui/windows/core-ui/launcher-ui.json) uses a fixed minimal interface. The [gallery](../examples/providers/gallery/launcher-ui.json) offers Night and Print. Theme choices belong to the provider that declares them. See [how to bind a theme](ui-elements.md#remember-a-launcher-theme).

## Give a provider its own settings

Keep stable keys and an ID unique to your implementation. The backend uses that
ID to store overrides separately, even for two providers of the same contract.
Switching back restores the earlier provider’s overrides. Change the version
when you update the implementation. A changed declaration or saved value
invalidates open edit snapshots for that provider.

| Owner | Where to declare fields | How to consume effective values |
| --- | --- | --- |
| Client protocol | Declare settings in the [binding](../sdk/client/examples/providers/client-protocol.json). | Reference the keys in the [data file](../sdk/client/examples/providers/core.client-protocol.example.json). The backend validates fields, grants and operation scope. |
| Native package module | `settings` array in its binding, as in [Luma levels](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/video-filter.json) | Read `info->settings` in `open`. Use [`streaming_setting`](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_settings.h) with a declared key. |
| Qt scene | Same array in [`launcher-ui.json`](../examples/providers/launcher/launcher-ui.json) | Read the matching page in `backend.plugins.settingsPages` after a successful state read. Observe the next reply to apply changes immediately. |
| Linked Rust provider | Pass a field builder to `builtin!` alongside the provider, as in [Grayscale](../sdk/runtime/src/video/layers.rs) | Call `prefs.linked(Self::MODULE)` on the session’s preferences when creating the instance. |
| Managed repository operation | The signed manifest declares fields supported by its [operation contract](plugins.md). | The backend verifies the artifact and applies the settings when binding the operation. A new operation needs an implementation in the host. |

The launcher never needs a plugin-specific editor. A scene can delegate to
`backend.plugins.showSettings()` or `showSettings(id)`. **Ctrl+Shift+P**
opens the same host window. The [plugin settings command](cli.md#plugin-settings)
works even when the scene is missing. An independent frontend can use the
[JSON protocol](plugin-protocol.md#portable-plugin-settings) directly.

Before adding a role, check whether a plugin could do the job with the existing ones. Name a new call after the resource the host owns, such as an image, a target or a device, not after the feature that needs it.

To add a new media role, define its input, result, lifetime and failure behavior
in the C header. Register the package slot in [`packaged.rs`](../sdk/plugins/src/plugins/packaged.rs)
and the required callbacks in the [shared loader](../sdk/plugins/src/native.rs) and the typed factory in the [player adapter](../sdk/runtime/src/plugins/native.rs).
Keep the operation at its point of use, open the selected implementation on
the owner thread and retain the linked path for packages without a binding.
Decide in `Slot::sharing` how several providers of the role live together, and in `Slot::can_support` whether one can run behind another.
Extend the [installer](../ui/windows/install-rebuild.ps1) and
[substitution test](../scripts/test-media-providers.py) together. Preserve the
v1 table prefix and size checks for existing roles.

## Native media providers

Implement the C ABI in [media_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/media_provider.h). Export `streaming_get_media_v1` and return a static `StreamingMediaV1` with version 1, its byte size, matching ID and contract, `open`, `close` and the callbacks for one role. Use host bitness and C calling conventions. Leave unrelated callbacks null and keep exceptions inside the module. The application resolves only the selected package files. Inventory reads descriptors without loading native code. `tsuki plugins check-media` loads the selected libraries, checks their tables and saved settings, then unloads them without opening a device.

The viewer opens video and input providers on its owner thread. GameStream audio opens in the disposable output process. A native session opens its package audio and data outputs on the session worker. Every successful open has exactly one close before unload, including failed startup of a later component. The host passes effective settings as a null-terminated array of borrowed UTF-8 key/value pairs. Copy the values you need during open. Each callback borrows its arguments for the call. The SDL window remains valid through renderer close. A running instance keeps its original configuration.

* **Packet decoder** consumes complete coded access units and their metadata. Copy any compressed data needed after `send`. Return a complete planar frame and its matching metadata from `receive`, or zero when drained. The host caps output at 16 receive calls per unit. `reset` starts a new reference chain. The isolated packet adapter supports software decode. A trusted native codec needs the hardware capability for a hardware-only request.
* **Decoder policy** selects linked implementations within the caller's offer. Use the [independent example](../sdk/client/examples/decoder/README.md) with `decoderPlan` and `StreamingDecodePolicyV1` to choose software, hardware, or hardware with software recovery. Tsuki selects and owns the actual VA-API, D3D11VA or other permitted device and checks decoded output. Linux hardware probing requires an explicit VA-API preference or hardware requirement. A policy receives no packets or surfaces.
* **Filter** edits the decoded frame in place after the optional signed luma operation or linked grayscale stage. It receives tightly packed Y, U and V planes with the negotiated subsampling and sample depth. See the [working example](https://github.com/Nonary/Streaming-SDK/blob/main/client/examples/levels.c).
* **FSR Frame Smoothing** extends the media table with [one size-checked callback](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/repair_provider.h). Playback checks the boolean `enabled` setting before loading the module. Explicit package preflight still checks the ABI while disabled. The size-checked open structure supplies the session’s VRR frame interval tolerance in microseconds. Linux uses a fixed-refresh-capable clock. When the provider advertises `STREAMING_REPAIR_VULKAN_FSR`, the PyroWave presenter sets that flag, supplies a null device and passes the extended schedule. The provider returns the motion fraction and the presenter applies FSR to its decoded images. Other Linux codecs lend the SDL OpenGL renderer. On Windows the host lends the DXGI device through close and passes a pre-HUD RGB surface, the previous presentation target and an optional scheduled VRR timing request. The renderer or provider retains the previous real image on the GPU. The provider can suggest a deadline and replace pixels for that slot. Only the presenter submits the picture. See [FSR Frame Smoothing](judder-repair.md) for build and test instructions.
* **Renderer** receives the borrowed SDL2 window and final frame. It owns graphics resources. Use the OpenGL or Vulkan window capability if needed. Report accepted or skipped submissions. To receive decoder output time, advertise `STREAMING_RENDER_DECODE_OUTPUT` and check for the same flag in `open`. Only then read the extended `StreamingRenderFrameV1` in `submit`. Its `decoder_output_us` uses the local decode submission clock before filters. Zero means unknown. Display timestamps remain unknown. Wayland feedback requires a linked presenter. The RGB oracle requires the linked SDL renderer. DXGI VRR and Ultra Low Latency require the linked Windows presenter.
* **Controller source** supplies up to 16 basic gamepad states, primary first. Session code retains focus policy, face mapping, disconnect chords and release. The v1 package interface covers buttons, sticks and triggers. For optional battery reports on the primary controller, advertise `STREAMING_CONTROLLER_BATTERY` with a full `StreamingControllerMediaV1` table. The viewer calls `battery` on the polling thread after a nonempty sample. Return 1 with state and percentage as defined in the header, 0 for unavailable or a negative code on error. An invalid reading skips that update while button input continues. The [extended source table](sdk-extensions.md#existing-media-slots) adds indexed contact surfaces, primary sensors and feedback. Its `attached` callback routes additional controller states. A separate `battery_at` callback can report readings for those indices.
* **Draw and source** can use isolated software graphics or a [viewer-owned drawing plan](draw-plugins.md#effects). Direct D3D11 device access requires trusted native execution.
* **Desktop input** maps focused viewer events to at most four legacy reports using [desktop_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/desktop_provider.h). Returning `STREAMING_DESKTOP_DEFAULT` passes one event on. The host handles local shortcuts first, validates the full batch and releases held input on focus loss or failure. A malformed result suspends desktop capture for that session.
* **Audio output** receives the actual rate and channel count at open. The base worker callback receives interleaved signed 16-bit PCM. The optional [data view](sdk-extensions.md#provider-defined-streams) describes encoding, layout, stride, rate and byte count. `reset` discards queued audio on mute. The worker retains Opus decoding and shutdown. Return immediately with queued or dropped. Keep stdout free for worker IPC.
* **Data output** accepts a provider-defined stream via `data-stream-v1 data-output`. Its provider owns interpretation and timing. A data-aware audio output can accept an independent stream via `data-stream-v1 audio-output`.

See [SDK extensions](sdk-extensions.md) for the optional filter, input and audio tails and the session worker. The extended mapper can emit 16 reports on an event or focused poll. Desktop and audio providers may independently opt into local controller feedback.

A broken explicit media binding is an error for that operation. It cannot silently choose the linked implementation. Audio retains its existing warning and video-continuation behavior. Remove the binding to return to the linked default on the next invocation. The host provider owns pairing and authorization. The session provider manages transport. The viewer owns queues, window lifetime and coordinated teardown.

## Launcher and pacing contracts

* For **pacing**, export `streaming_get_pacing_v1` returning a static, complete
  [`StreamingPacingV1`](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/pacing_provider.h) function table. Version,
  size and required callbacks are checked before use. The optional
  `capture_stats_with_window` tail is used only when present in the reported
  table size; older `/1` plugins still load. Build for the backend's
  architecture/C ABI. `open` receives the qualified session mode and a nullable
  pointer to the six `--vrr` integers (use only during `open`). The presenter
  still owns the window, swapchain, V-Sync, output eligibility, timed waits and
  feedback matching; the plugin plans deadlines and consumes actual feedback.
  The same provider supports fixed-refresh frame pacing without enabling VRR.
  If the provider is missing or incompatible, the built-in presenter logs a warning and runs without policy pacing or its graph data. `plugins check-pacing` checks
  loading and ABI without opening a window; it does not test monitor support.
  A binding with settings also requires `streaming_configure_pacing_v1` from
  [provider_settings.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/provider_settings.h). The host calls it
  before opening the policy. Existing bindings without fields keep the original
  ABI. The stock graph line width is independent of per-PC VRR settings.
  See [timing proposals](#timing-proposals) to coordinate with a repair provider.
* For the **launcher UI**, build a Qt 6 binary resource collection with `rcc --binary`
  containing `:/Main.qml` and its assets. The entry point must create a `Window`.
  The host supplies context objects `backend`, `discovery`, `artwork` and root
  properties `cliRequest`, `launcherPreferences`, `launcherUpdates`.
  `launcherPreferences.uiProviderId` identifies the loaded binding. It is empty
  in the isolated packaging smoke test. Native
  input uses `markPhysicalInput(method)`, `routePadButton(family, button)`,
  `gamepadConnected` and `sessionOwnsInput`; the packaging smoke calls
  `smokeShelf()`. The shipped scene includes the Video settings editor. A
  missing or incompatible scene is a launcher startup error, **not** permission
  to find QML elsewhere. Headless backend commands do not require a GUI plugin.

### Timing proposals

The DXGI presenter passes a repair provider's timing intent to the selected
pacing provider before planning the frame. No shared state or provider ID
check is needed. Both providers can be replaced independently.

The optional request tails in [repair_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/repair_provider.h)
preserve the `StreamingRepairFrameV1` prefix. Check the platform and the request's
`size` before reading a tail. DXGI passes `StreamingDxgiRepairFrameV1` and Linux
passes `StreamingGpuRepairFrameV1`. Both report how much of the current pre-decode
queue overlapped the preceding deliberate hold, in microseconds. Linux also
passes the previous effective handoff, the decode and draw costs of a completed
Vulkan slot, and an optional output pointer for the earliest feasible display
time. Zero means unavailable. A provider must never retain the pointer.
Older hosts can still supply the shorter requests.

| From [video-repair/1](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/repair_provider.h) | In [StreamingTimingProposalV1](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/pacing_provider.h) |
| --- | --- |
| On scheduled VRR, set `schedule->target_us` and `schedule->source_period_us` even if the original pixels are kept. | `STREAMING_TIMING_CADENCE` supplies a future QPC deadline and the intended interval from the preceding picture, both in microseconds. The deadline must be within 40 ms and the period longer than one refresh and at most 25 ms. |
| Return 1 after reconstruction and write `*rtp`. | `STREAMING_TIMING_RECONSTRUCTED` supplies `intended_rtp` in 90 kHz ticks. Zero is valid at wrap. Exclude this picture from measured and modeled capture latency. |

The flags are independent. The optional `plan_with_proposal` tail in
`StreamingPacingV1` receives the **original** frame metadata and the proposal for
the duration of one call. Check the proposal size before reading its fields.
Return the proposed deadline to use its cadence and wait budget. Returning
another deadline declines the cadence. The presenter still enforces spacing
and queue limits and reports the effective deadline through `commit`.

Without a valid flag, the presenter calls `plan` normally. If the optional
callback is absent, the presenter keeps the legacy behavior of passing
reconstructed RTP with capture fields cleared when pixels were replaced,
then applying a valid schedule after planning. Only one plan controls each real submission.
The [C fixture](../sdk/runtime/native/tests/repair_planning.c) exercises both paths.

Core VRR 1.6.4 adds an optional `repaint_stats` callback to `StreamingPacingV1`.
Check `streaming_pacing_has_repaint_stats` before calling it. The presenter supplies
session counts. On scheduled VRR the provider replaces them with counts from
the [pacing score window](judder-repair.md#pacing-score). When `score_valid`
is set, divide signed `gain_ppm` by 10,000 for percentage points. This is
read-only telemetry. The fixed-size `StreamingPolicyStats` layout is unchanged.

Core VRR 1.6.5 adds the optional `repair_needed` callback. After checking
`streaming_pacing_has_comparison`, the scheduled Wayland Vulkan presenter calls
it before preparing each picture. This starts an independent ordinary VRR
comparison. When it returns zero, the presenter sets `observe_only` in
the size-checked `StreamingAdaptiveRepairFrameV1` request. The repair provider
retains source history for stall prediction and returns no timing proposal
or pixel correction. A `score_valid` value of 2 compares against ordinary
VRR, while 1 retains the fixed-handoff RTP comparison. GPU pixel counts
are separate from the provider's shader pass count.

Core VRR uses [interval-feedback pacing](presentation-timing.md#interval-feedback-playback)
for Windows and ordinary VRR alongside [Wayland timed FIFO](presentation-timing.md#adaptive-playout-on-wayland)
on Linux Vulkan. The provider snapshot exposes the [display smoothness score](presentation-timing.md#score-accounting)
in `quality_ppm` when `evaluated_us` is nonzero. The optional `score` callback
returns the rolling pair and miss counts, measurement source and display coverage. Call it through
`streaming_pacing_score` to support providers with a shorter `video-pacing/1` table.
Core VRR 1.9.4 adds the optional `intended_interval` callback. Check
`streaming_pacing_has_intended_interval` and read it immediately after `commit`.
The value is the intended spacing in microseconds for both Smoothness windows. Zero means the provider
has no eligible motion pair. Keep the value with that presentation ID for delayed
display feedback.

Core VRR 1.9.6 appends the optional `timed_slot` callback. Check
`streaming_pacing_has_timed_slot` and read after `plan` and before `commit`.
It returns the same smoothed source time used by `intended_interval`,
in client microseconds before buffering. Zero means there is no RTP slot.
The Wayland presenter associates the slot with the original presentation
ID so GPU and display callbacks can arrive in either order.

### Build and verify

See the [Windows dependencies](windows-media.md).
`sdk\modules\client\core-vrr\build.cmd` installs the pacing slot in
`backend-target\release`. For frame smoothing, build `sdk\modules\client\core-repair\build.cmd` as well. Qmake builds the UI slot beside `Tsuki.exe`.
The Windows installer stages each selected binding and artifact from the build
outputs. It checks pacing and media ABIs, the backend fixture, the chosen scene
and the embedded settings editor before promotion. Use
`ui\windows\install-rebuild.ps1 -StageOnly` in the release workspace to
exercise those checks in a disposable directory without promotion.
On Linux, `scripts/test-pacing-adapter.sh` replays frames through the separately
loaded shared library. `scripts/test-launcher-provider.sh /path/to/tsuki-launcher /path/to/tsuki`
exercises the production UI, removes it, selects a different scene and rejects
invalid bindings, all on a disposable copy of the host.
