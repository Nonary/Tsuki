# Draw on the stream picture

`video-draw/1` lets plugins add to the finished picture on the GPU. Zoom, split screen, menus, a local pointer and colour effects are all plugins on this contract. They can run at the same time without knowing about each other, and the host has no function for any of them.

Built-in drawing runs on Windows DXGI and Linux SDL OpenGL or PyroWave Vulkan. Use the [SDK examples](../sdk/client/examples/draw/README.md) for the matching backend. Software fallback plays without GPU layers. A replacement renderer owns its own composition.

## Pick what you need

Include [draw_provider.h](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/draw_provider.h) and implement any of these:

| Function | For | Shared with other plugins |
| --- | --- | --- |
| `layer` | Menus, pointers, counters, a second picture | Always. Every plugin draws on its own surface. |
| `viewport` | Zoom (`picture.view`) or split screen (`picture.place`) | A zoom and a split screen work together. Two zooms need a choice. |
| `effect` | Changing the whole picture (`picture.effect`) | All claimants must [opt into stacking](core-plugins.md#stack-an-operation) when declaring claim modes. |

The binding of a plugin with `viewport` or `effect` has to [claim](core-plugins.md#run-several-plugins-together) that part of the picture:

```json
{"contract":"video-draw/1","id":"core.video-draw.zoom","name":"Zoom","claims":["picture.view"]}
```

Return NULL from `open` if `base.size` is too short or `backend` is not one you know.

## What the host does

```text
picture → effect → view and place → layers → HUD → Present
```

This sequence is fixed, so nobody has to set an order. The host alone draws its HUD and calls Present, which keeps VRR timing in one hand. A draw plugin cannot delay or skip a present. It can only take time on the presenter thread. After 30 measurements in a row over a quarter of a frame interval, counting CPU and GPU time, the host logs one warning that names the plugin.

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

Read `STREAMING_IMAGE_PICTURE` and write the whole target. `STREAMING_DRAW_PREVIOUS` also lends the previous stream picture, before any plugin changed it. An effect costs one full-size GPU copy per picture. So does a layer that asks for the picture below it with `STREAMING_DRAW_PICTURE`.

## Take input

A layer with `STREAMING_LAYER_POINTER` gets the clicks and touches inside its area. One with `STREAMING_LAYER_FOCUS` gets the keys, and the mouse while it is captured for relative motion. The game gets everything else.

They arrive at the [`desktop-input/1`](https://github.com/Nonary/Streaming-SDK/blob/main/client/include/desktop_provider.h) plugin with the same ending: `core.desktop-input.menu` belongs to `core.video-draw.menu`. Those events carry `STREAMING_INPUT_LAYER`. A press and everything until its release go to the same place, even if the layer closes meanwhile. Return `STREAMING_DESKTOP_DEFAULT` to pass an event on as if the layer were not there.

One library can hold both halves and share its state. Export `streaming_get_provider_v1(contract)` and point the second binding at the same file:

```json
{"contract":"desktop-input/1","id":"core.desktop-input.menu","name":"Menu input","library":"core.video-draw.menu","claims":["input.key.F8"]}
```

The claim here is the key that opens the menu. With `"claims":[]` a plugin only watches, which is all a local pointer needs.

Controllers do not take this path yet. Their buttons still reach the game while a menu is open.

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
| `pattern.c` | A source |

[`scripts/test-draw-plugins.sh`](../scripts/test-draw-plugins.sh) builds the examples and checks their pixels in 8-bit and 10-bit. It runs zoom, split screen, menu and pointer together in every possible load order and expects the same picture each time. It also covers failures, leftover state, previous pictures, HDR white and malformed sources. It then runs the real presenter in a small window with stand-ins for SDL, FFmpeg and Composition, and checks each picture as it is presented. That covers the HUD, repeated pictures, colour mode changes and resizing. It runs on Windows, or on Linux with Wine.

This does not replace a playback check. HDR output, 4K cost and Composition VRR with draw plugins have not been measured on hardware.
