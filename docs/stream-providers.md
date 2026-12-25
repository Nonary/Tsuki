# Streaming protocols in Tsuki

The [Streaming SDK](../sdk/runtime/stream-providers.md) owns GameStream and the host and session provider contracts. See [transport selection](../sdk/runtime/stream-providers.md#choosing-a-gamestream-transport), [packaging](../sdk/runtime/stream-providers.md#package-the-two-providers) and [stream I/O](../sdk/runtime/stream-providers.md#stream-io). Tsuki supplies the [launcher](../ui/windows) and [plugin settings](core-plugins.md).

## Verify a replacement in Tsuki

Build the backend with `cargo build --workspace --locked --offline`. On Linux with X11 or Xvfb, run `python3 scripts/test-stream-providers.py`. To include pairing, app selection and live playback through the Qt bridge, set `M7_TEST_STREAM_BRIDGE` to the executable built from [bridge.pro](../ui/windows/tests/bridge.pro). The [SDK test](../sdk/runtime/tests/test-stream-providers.py) copies the executable and public headers to a temporary package, compiles the C providers without Core symbols, and runs a loopback peer. It exercises discovery, identity checks, private handoff, real H.264 decoding and submission, custom audio and data, clock reads, input, feedback, recovery, cancellation and cleanup. Its pairing state, devices and peer are test fixtures. The example ticket is only a correlation marker.
