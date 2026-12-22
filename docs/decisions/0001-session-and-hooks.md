# 0001 · Session ownership and hook scope

Accepted for the local seed on 2026-12-06. The initial native libraries were selected in [Decision 0002](0002-linux-video-slice.md).

A full-session middleware stack could wrap pairing, start, media and teardown uniformly. A wrapper that withholds a continuation would then be able to strand a session or suppress rollback. Each wrapper would need to understand certificate approval, transport callback lifetime and presenter thread affinity.

Use one session owner for start, stop, partial-start rollback, error classification and later reconnect. Keep replaceable operations at the media and control seams identified in the architecture. The owner selects providers at startup. Each provider releases the resources it acquired. A synchronous frame hook receives ownership and a consuming Rust continuation. It can transform the frame, forward once, decorate the result or explicitly skip. Wrapping the function nests hooks in a deterministic order. Only trusted, compiled hooks run in-process. This seed exercises that calling convention with a memory presenter.

An accepted submission describes a transfer to the next stage. The presenter reports visible display separately when evidence exists. An external observer cannot manufacture a display timestamp, promote an endpoint to trusted or choose a capture source. Keep hook invocations short. Place optional diagnostics behind a bounded, lossy mailbox once there is an actual consumer.

For the first live profile, evaluate a small Rust adapter over the pinned common-c transport and a separately owned software decoder. The protocol library starts after pairing and app launch. It already implements the RTSP and UDP stages that a native rewrite would have to qualify. Establish license compatibility, callback/allocator contracts, one active connection, cancellation and ABI build reproducibility before adopting it. If reuse is unsuitable, estimate a scoped Rust protocol implementation against independent fixtures and the same two-machine acceptance gate.

The seed has one package with a binary and library. Split out a native adapter when it requires a build or unsafe-code boundary. Revisit a versioned SDK or external worker protocol after a second independently maintained provider needs distribution. Until then the hook is an internal design prototype and source compatibility may evolve.
