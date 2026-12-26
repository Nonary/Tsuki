# Linux native plugin isolation

Status — first client integration, Linux x86-64 and AArch64 worker policy. Windows DLL isolation and other local native contracts remain open.

## What runs where

The launcher applies [Landlock](https://docs.kernel.org/userspace-api/landlock.html) before Qt starts display threads. Children inherit those restrictions. The backend restricts the process again before a command can load a package provider. A loader guard rejects a missed initialization path. With the switch on, a failed setup stops loading. The direct backend CLI also defaults to on. Set `M7_PLUGIN_SANDBOX=off` explicitly for a comparison using trusted code.

| Code | Access while enabled |
| --- | --- |
| Packaged scene and native providers | Shared process policy for runtime libraries, system configuration, fonts, display, audio and input devices, application state and command-specific files. Package artifacts are read-only. Providers still share client memory, network and any open descriptors. Host and session code can reach pairing state. |
| Repository operations | Existing signature checks, receipts and fixed operations. Catalogs cannot request native execution, a GPU or guest privileges. |
| Local native filter | A new child per session. Host supplies a sealed snapshot, effective settings and host-sized frame buffers over a private socket. The worker allows reads of runtime libraries and the loader cache, plus the optional selected render node. No writable host directory, inherited environment, profile access or new sockets. |

Landlock needs ABI 3 or newer. ABI 8 supports applying the policy to existing threads. Older kernels must enter with a single thread. Existing file descriptors and some metadata operations fall outside Landlock's scope. Bundled native code remains trusted because it shares application objects and can use client capabilities. Do not treat the shared policy as isolation between bundled modules.

## Local worker

Admission accepts a JSON binding up to 64 KiB and an ELF library up to 3 MiB. The existing 8 MiB store limit still applies. The local namespace separates the installation ID from the library's ABI ID. The digest detects mismatched bytes and does not authenticate a publisher. Startup checks the binding and digest again. Constructors and ABI lookup run inside the worker after filesystem, resource and [seccomp](https://docs.kernel.org/userspace-api/seccomp_filter.html) restrictions. A rejected startup never retries with more access.

Only complete replies replace a frame. Startup has four seconds and each frame has 250 ms for the full request and response. A failed frame closes the worker, issues a warning and lets the original picture continue. These are failure limits. Copying full frames across processes has a performance cost. The initial policy supports synchronous CPU filters and excludes additional threads, peer plugin APIs and direct Vulkan presentation.

The optional guest mode maps the current user and group to ID 0 in a [user namespace](https://man7.org/linux/man-pages/man7/user_namespaces.7.html). The launcher retains a namespace descriptor and only the filter worker joins it. The device grant is independent of guest mode. For CLI testing use `M7_PLUGIN_GUEST_ADMIN=on` and `M7_PLUGIN_GPU=0000:00:02.0` with the actual PCI address from the machine. The worker checks the PCI identity, device type and DRM minor before granting one [render node](https://docs.kernel.org/gpu/drm-uapi.html#render-nodes). This exposes the selected device's driver interface. Vendor-specific device nodes, hardware encoding and host administrator operations are outside this initial implementation.

## Validation

Run from the checkout with the backend already built. Omit optional flags on systems without Qt, unprivileged namespaces or a suitable GPU. The GPU check needs libdrm headers. The fixture builds its own libraries and uses a disposable portable package.

```sh
mkdir -p target/sandbox-bridge
(cd target/sandbox-bridge && qmake6 ../../ui/windows/tests/sandbox.pro && make)
python3 scripts/test-plugin-sandbox.py target/debug/moonlight-7 \
  --qt target/sandbox-bridge/test-sandbox --guest --gpu 0000:00:02.0
```
