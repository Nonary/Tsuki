# Tsuki: ownership and SDK changes

Start with `git remote get-url origin`, `git status --short --branch`, `git ls-tree HEAD sdk` and `git submodule status`. Verify this is the intended checkout of `Nonary/Tsuki` or an authorized fork. Preserve existing work. Archived implementations are historical evidence, not a feature list.

Tsuki owns the launcher, product configuration, packaging and distribution. Follow `client/src/main.rs` through the SDK bindings into `sdk/runtime/`. Streaming, input, playback and session behavior belong to the active client provider or SDK runtime. Render provider-supplied actions rather than interpreting seat types or selecting launch versus resume in generic UI. Do not implement controller-specific policy in Tsuki.

- Trace the **pinned** SDK’s feature flags, provider registration and callbacks. Check the current `Nonary/Streaming-SDK` or active external plugin before adding anything. Explain why an application change is necessary.
- Keep the Hollywood Principle: the runtime invokes providers; providers decide policy. The trusted broker checks permissions, validates decisions and owns resource lifetimes. Test with the provider enabled and disabled or replaced.
- Implement and test shared changes in the owning SDK or plugin repository, not a detached submodule. Advance this app’s SDK pin only if needed, then test the consuming build. Do not update the other app by default. Before publishing a pin, ensure the dependency commit is available upstream.
