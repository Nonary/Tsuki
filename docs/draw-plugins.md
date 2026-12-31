# Draw on the stream picture

`video-draw/1` lets plugins configure GPU sampling and add to the finished picture. Zoom, split screen, menus, a local pointer and colour effects are all plugins on this contract. They can run at the same time without knowing about each other.

Built-in drawing runs on Windows DXGI and Linux SDL OpenGL or PyroWave Vulkan. Use the [SDK examples](../sdk/client/examples/draw/README.md) for the matching backend. Software fallback plays without GPU layers. A replacement renderer owns its own composition.

## Pick what you need

Include [draw_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/draw_provider.h) and implement any of these:

| Function | For | Shared with other plugins |
| --- | --- | --- |
| `layer` | Menus, pointers, counters, a second picture | Always. Every plugin draws on its own surface. |
| `viewport` | Zoom (`picture.view`) or split screen (`picture.place`) | A zoom and a split screen work together. Two zooms need a choice. |
| `effect` | Changing the whole picture (`picture.effect`) | All claimants must [opt into stacking](core-plugins.md#stack-an-operation) when declaring claim modes. |
| `plan` | Configuring the viewer’s scaling pass (`picture.effect`) | Exclusive by default. Can combine with other stackable plans, layers, zoom and placement. |

The binding of a plugin with `viewport`, `effect` or `plan` has to [claim](core-plugins.md#run-several-plugins-together) that part of the picture.

```json
{"contract":"video-draw/1","id":"core.video-draw.zoom","name":"Zoom","claims":["picture.view"]}
```

Return NULL from `open` if `base.size` is too short or `backend` is not one you know.

## What the host does

```text
picture → effect → view and place → layers → HUD → Present
```

The host draws its HUD and calls Present. Time spent on frame callbacks can delay presentation. After 30 measurements in a row over a quarter of a frame interval, the host logs one warning that names the plugin. An isolated callback can wait for GPU work, so the host uses the longer of callback duration and GPU interval to avoid counting that wait twice. A plan has no frame callback. Its cost is part of the viewer's sampling pass.

A plugin that reports an error is off for the rest of the session. The others never notice. A failed effect gives the original picture back.

## Layers

Your surface is as large as the window, transparent, and keeps what you drew. Clear it before you draw something else and return 0 while nothing changes. `fresh` says that it is empty again, for example after a resize. Always draw in sRGB. The host converts it on an HDR display, with white at 203 nits.

Set `area` to the part of the window you cover. An area without a size hides the layer and frees its surface once it is not needed.

From bottom to top:

1. `STREAMING_LAYER_BACK`: more picture, such as the other half of a split screen
2. Layers that take no input
3. Layers with `STREAMING_LAYER_POINTER` or `STREAMING_LAYER_FOCUS`
4. `STREAMING_LAYER_CURSOR`: a mouse pointer

Within a level the one opened or clicked last is on top, as with windows on a desktop.

## Zoom and split screen

Fill in the half of the viewport you claimed. `source` is the part of the stream that shows and `destination` is where it goes in the window. The host draws the picture there in its own shape and maps mouse and touch to match.

## Effects

For accelerated sharp bilinear upscaling, debanding or ordered dithering, follow the [independent SDK example](../sdk/client/examples/draw/README.md). Keep **Sandbox core plugins** on. The viewer opens an `"effectPlan":true` provider with backend `STREAMING_DRAW_PLANNING`. Its only output is a validated 16-byte setting record. The viewer applies it while sampling the original video, before layers and the HUD. Settings listed in `liveSettings` can refresh the plan during playback. The worker needs no graphics API, picture data or device access.

This works on Windows DXGI, Linux desktop OpenGL 3.3 with 8-bit IYUV and Linux PyroWave Vulkan. An unsupported backend skips the plan. The same shaders can also run on software drivers. Check the renderer in the logs before attributing work to a physical GPU.

To combine effects in one sampling pass, each [cooperating provider](../sdk/client/examples/draw/README.md#combine-independent-sampling-plans) declares `"effectPlan":true` and `"claims":{"picture.effect":"stackable"}`. The viewer uses the maximum of each setting across active plans. Reducing one provider’s debanding cannot weaken another’s request. A stopped or revoked worker loses its own contribution. A mix of plans and frame callbacks requires a choice.

For a custom `effect` callback, read `STREAMING_IMAGE_PICTURE` and write the whole target. `STREAMING_DRAW_PREVIOUS` also lends the previous stream picture, before any plugin changed it. An effect costs a full-size picture copy, as does a layer that asks for the picture below it with `STREAMING_DRAW_PICTURE`. Isolated callbacks default to software Mesa or D3D11 WARP. In Core plugins, **GPU for custom shaders** lets you choose a device for each trusted draw library independently. The choice applies to the next stream and includes companion callbacks in the same worker. When another library supplies the draw callback, the launcher lists both IDs. Permission follows updates to the same pair. A change of library needs a new choice. A controller in a separate worker keeps its own permissions. Select **Software only** for a library to revoke its access. Removing access for missing libraries preserves choices for the installed ones.

On compatible Linux desktop GL, Linux Vulkan and Windows D3D11 devices the SDK shares two dedicated textures for a single current picture. Each accelerated overlay has a separate retained output. Look for `shared GPU textures` and `shared overlay texture` in the log. Linux Vulkan uses GPU blits to convert the row order for 8-bit and 10-bit pictures and for overlay repaints. Workers keep private contexts and never receive the viewer's device, decoder surface, swap chain or another overlay's output. Layers that request the picture still receive that input separately. A paired video filter consumes planar frames. Without compatible devices the SDK uses bounded pixel transfers and clips overlay updates to their visible area.

An approved standalone picture effect and its matching frame copy share a dedicated isolated worker. A package that also handles focused input or session hooks stays in the general worker. Check `STREAMING_OPEN_ISOLATED` and `STREAMING_DRAW_ACCELERATED` independently. The library filename is a staging detail. A device selection can still fall back to software. Look for `worker reports accelerated rendering` and the shared-texture messages in the same session.

### Measure playback with overlays

Run `tsuki video-fixture CLIP --mode=2560x1440x120 --profile=hevc --stats --presentation=borderless,1,1` with a loopable, length-prefixed HEVC clip. First verify the decoded and processed digests and visible image. Then add `--benchmark-seconds=60` to time the playback loop without the two full-frame digest passes or luma hash. The mode describes the input. Check the output resolution separately. On Linux, add `--wayland-feedback` for compositor timestamps and `--vaapi` to request VA-API. Compare submission counts with actual compositor callbacks. A paced presenter can return after a CPU deadline while still displaying on time. Check for discards and long presentation intervals. See the [SDK playback notes](../sdk/runtime/README.md).

## Take input

A layer with `STREAMING_LAYER_POINTER` gets the clicks and touches inside its area. One with `STREAMING_LAYER_FOCUS` gets the keys, and the mouse while it is captured for relative motion. The game gets everything else.

They arrive at the [`desktop-input/1`](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/desktop_provider.h) plugin with the same ending: `core.desktop-input.menu` belongs to `core.video-draw.menu`. Those events carry `STREAMING_INPUT_LAYER`. A press and everything until its release go to the same place, even if the layer closes meanwhile. Return `STREAMING_DESKTOP_DEFAULT` to pass an event on as if the layer were not there.

One library can hold both halves and share its state. Export `streaming_get_provider_v1(contract)` and point the second binding at the same file:

```json
{"contract":"desktop-input/1","id":"core.desktop-input.menu","name":"Menu input","library":"core.video-draw.menu","claims":["input.key.F8"]}
```

The claim here is the key that opens the menu. With `"claims":[]` a plugin only watches, which is all a local pointer needs.

Controller input reaches the game by default. A matching `session-hooks/1` provider
can request [viewer menu navigation](https://github.com/Nonary/Streaming-SDK/blob/main/runtime/viewer.md)
through `navigation.menu`. After approval, Start+Y on the primary controller opens
the menu. Only its own focused panel can capture D-pad directions, A and B.
Other buttons and other controllers still reach the game. The hook receives
actions such as `open` and `select` without controller identity or raw input.

## Add a second picture

`video-source/1` supplies one more image to every draw plugin: a camera, a second computer or a test pattern. Capture on your own thread. `read` returns the newest image and must not block. Change `id` whenever the pixels change, or the host keeps the old upload. Images are RGBA8 or BGRA8 up to 8192 pixels a side, or a D3D11 view on the lent device. Up to eight sources can run.

A source does not appear by itself. A draw plugin puts it on its layer and finds it by provider ID with `streaming_find_image`.

## Animate

`redraw` asks for another pass when no new picture is due, at most every 16 ms. The repeated picture does not count as a stream frame for pacing or FSR.

## Examples and tests

| [Example](https://github.com/Nonary/Streaming-SDK/tree/main/client/examples/draw/) | Shows |
| --- | --- |
| `zoom.c` | A viewport without any drawing |
| `split.c` | A viewport and a second picture on a layer |
| `menu.c` | A layer that takes keys and clicks, both halves in one library |
| `cursor.c` | A pointer that watches input |
| `warm.c`, `vignette.c` | Two effects. The second supports the first, which knows nothing about it. |
| `plan.c` | A standalone sampling plan with three live controls and no frame callbacks |
| `cooperate/upscale.c` | A separate plan that combines with the cooperative binding for `plan.c` |
| `pattern.c` | A source |

[`scripts/test-draw-plugins.sh`](../scripts/test-draw-plugins.sh) builds the examples and checks their pixels in 8-bit and 10-bit. It runs zoom, split screen, menu and pointer together in every possible load order and expects the same picture each time. It also covers failures, leftover state, previous pictures, HDR white and malformed sources. It then runs the real presenter in a small window with stand-ins for SDL, FFmpeg and Composition, and checks each picture as it is presented. That covers the HUD, repeated pictures, colour mode changes and resizing. It runs on Windows, or on Linux with Wine.

This does not replace a playback check. HDR output, 4K cost and Composition VRR with draw plugins have not been measured on hardware.
