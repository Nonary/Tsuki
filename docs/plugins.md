# Plugins in Tsuki

Open **Settings → Plugins**. You don’t need to select a PC or pair a host.

- **Available:** Browse the bundled Tsuki Collection and plugins from repositories you add. Open a plugin for details. Installing adds it to your library **disabled**; it does not change playback on its own.
- **Installed:** Enable the plugins you want, adjust supported settings, install updates, or remove a plugin. Disabling keeps its installation and settings. Changes apply when starting a new real stream, not to the Demo PC animation or a stream already in progress.
- **Core:** See every core provider reported by this installation. Each row shows its name, version, identifier and contract. **Configure** appears when the provider offers settings. Core providers are selected by the application package.
- **Repositories:** Add the HTTPS address supplied by a publisher. Review the source before trusting it. Refresh a repository to see new versions; loss of connectivity does not turn off installed plugins. The built-in collection is shipped with the application and works offline.

**Installed → Included core plugins** lists [providers supplied by the package](core-plugins.md). Use **Settings → Video → VRR** for per-PC enablement and tuning. The timing graph line width is a plugin preference. **Settings → Diagnostics** shows the provider inventory. Presence in that list does not establish hardware compatibility.

Press **Ctrl+Shift+P** to open the host's plugin settings window from a Qt launcher. If the scene is missing, run the [plugin settings command](cli.md#plugin-settings) for your platform. You can add an ID such as `core.grayscale` to focus a page. Use **Defaults** and then **Save** to follow the provider's defaults again. Changes apply on the next use. A running game keeps its current settings.

## Automatic updates

**Settings → Plugins → Installed → Automatically update installed plugins** is on by default. Tsuki checks at launch if a check is due, then every six hours while the launcher is open. Updates preserve the enabled state and settings and apply to new streams. You can run one check with `tsuki plugins auto-update`.

Tsuki checks installed plugins from trusted HTTPS repositories and GitHub releases on their selected channels. The bundled collection follows the catalog shipped with Tsuki. A failed check or invalid signature leaves the installed plugin available offline. A change to a third-party signing key, publisher or requested access needs review. Local ZIPs and standalone native filters stay manual. Core modules have their own update policy under **Settings → About**.

## Install a release

Open **Available → ZIP or GitHub**. Choose a publisher’s release ZIP or paste a public repository URL such as `https://github.com/owner/repo`. Choose **Stable** or **Pre-Release**, then **Review source**. Stable skips previews in a signed catalog. Pre-Release accepts the highest signed version for each plugin ID, including preview versions. For GitHub, Tsuki checks the newest published release in that channel among the latest 100 entries. It skips drafts and stays on your chosen channel. The release must contain signed catalog assets or a plugin ZIP. If several ZIPs are present, Tsuki looks for a single one with “Tsuki” in its name.

Check the publisher and access summary before installing. A fixed table changes picture brightness or remaps controller buttons without running plugin code. If access details are unavailable, verify the requested operations before proceeding. Compare the signing fingerprint with the one the publisher supplies independently. For a collection, use **Next plugin** to choose an item, then **Trust and install**. Enable it in **Installed** when ready. Other items from the same ZIP appear in **Available** and work offline. For a local ZIP, open the newer archive to update manually. Updates keep settings and the enabled state.

Use a [signed Tsuki collection](../examples/plugins/README.md). The ZIP size limit is 4 MiB. GitHub’s source archives and loose native libraries cannot be installed this way. Keep using the same source for updates. A local ZIP uses the publisher fingerprint as its identity, and GitHub uses the repository address.

## Multiseat

Multiseat is enabled by default. Ordinary **Play** and **Resume** still use the standard stream unless you choose a desktop or set an isolated default. The explicit console action requests an exclusive session and cannot join a live stream.

Pair a supported Amaterasu host and choose **Launch in isolated session** in the game’s options. If you previously disabled Multiseat, enable it in **Settings → Plugins → Core** and reopen the library. The same console pairing opens a separate Windows desktop with its own display, sound and input. Reopen the same app within the host’s grace period to resume. Save your work before leaving because the host can sign out the desktop when that period ends. Hosts with shared Windows profiles alone remain console-only.

**Always launch in an isolated session** blocks Play when isolation is unavailable. Choose **Launch in console session** in the app’s options to override the preference once. An unavailable isolated launch or resume never redirects to the console. Only an independent host on a separate port needs its own pairing. [Tsuki as a Service](../ui/windows/README.md#tsuki-as-a-service) always uses the managed desktop.

Choose **Quit isolated game** on the active game to close that session. The launcher checks the device, game and session generation before sending the request. Refresh the library if the session has changed. The console game stays open.

## Core plugin sandbox

Tsuki runs stock core plugins in one shared [SDK User worker](decisions/0008-plugin-sandbox.md) by default on Linux and Windows. Supported [third-party core plugins](decisions/0008-plugin-sandbox.md#third-party-core-plugins) run in separate workers with the same setting enabled. The client handles devices and network connections. Drawing plugins exchange pixels and receive no direct device grant.

To troubleshoot a trusted package or use a legacy native provider, clear **Settings → Diagnostics → Sandbox core plugins** and restart Tsuki. Native code has full access to the client. Re-enable the setting and restart to restore isolation. This choice only affects core plugins.

## Local filters

On Linux and Windows, open **Plugins → Available → Local filter**. Copy a matching pair such as `highlight.worker` and `highlight.json` to the folder shown. Select **Rescan**, choose the file and select **Install filter**. Review the filter in **Installed** before enabling it. Full-frame filters receive decoded pictures and frame timing. You can enable up to four local filters. Each runs in its own worker. The player applies them in installed-ID order.

Each [executable filter](decisions/0008-plugin-sandbox.md#local-filters) runs in its own SDK User sandbox even if you turn off core plugin isolation. Windows accepts a matching 64-bit console executable, packaged with the `.worker` extension. Use a self-contained binary with system dependencies only. Linux also supports legacy shared libraries with Landlock ABI 3 or later.

For an unsigned Linux `video-filter/1` shared library, use a pair such as `levels.json` and `levels.so`. Windows local import rejects DLLs.

On Linux, direct PyroWave playback can use [sampled overlays](../sdk/runtime/sandbox-providers.md#sampled-overlays-on-linux-pyrowave) when all enabled local filters support them. Color-aware filters receive the original YUV samples and the picture’s HDR and range flags. Luma-only filters receive brightness only. No GPU grant is needed. Mixing in an ordinary filter keeps full-frame processing.

The **Local filter** page also contains two optional permissions for legacy libraries. **Guest administrator for local filters** gives the worker UID 0 in a private Linux user namespace after restart. It grants no host administrator rights. **GPU for local filters** defaults to **No GPU**. Select a PCI address to let local filters open that GPU’s render node on the next stream. If the selected GPU is unavailable, the filter cannot start. These choices leave the core plugins and viewer’s display GPU unchanged.

You can also import the existing example directly. The CLI accepts distinct filenames for the binding and library.

```sh
cc -shared -fPIC -Isdk/client/include sdk/client/examples/levels.c -o target/levels.so
target/debug/tsuki plugins manage install-native sdk/client/examples/video-filter.json target/levels.so
target/debug/tsuki plugins manage enable local.video-filter.levels
target/debug/tsuki video-fixture sdk/runtime/assets/sweep-720p.h264au --managed-plugins
target/debug/tsuki plugins manage uninstall local.video-filter.levels
```

## Storage and portability

The backend owns the library, configuration, repository pins and validated catalog cache. It stores core overrides in `core-settings-v1.json` next to the managed library, keyed by provider ID. Replacing a UI leaves these files in place. Windows uses the current user’s Local App Data; Linux uses `$XDG_DATA_HOME` (by default `~/.local/share`), including the private data home provided by Flatpak; macOS uses the user’s Application Support directory. The app-specific directory is `tsuki/plugins`. For a portable package, place `portable.dat` beside the backend executable. The plugin library then lives in the package’s `data/plugins`. All plugin references survive moving that directory tree together. This does not move host pairing identities. Relative XDG paths are ignored. Keep a portable installation on storage writable only by users you trust: signatures cannot protect locally saved repository approvals from someone who can replace both the application and its state. Managed directories reject links and reparse points rather than following them outside the data root.

## Trust and execution

The built-in repository is pinned in the backend. For an added source, HTTPS authenticates the server and the user decides whether to trust **that address and its signing identity**. A self-signed catalog fetched from an unfamiliar address is not official. Repository approval does not grant access to host pairing keys. Refreshes verify the catalog and its sequence; a new signing key needs authorization from the previously trusted key. Do not remove and re-add a source just to get past an unexpected identity change.

**Bundled releases and rollback.** Each backend ships one exact Tsuki Collection catalog for installs and updates. A newer backend can use a new signing key without invalidating installed plugins: it carries an approved release list of the exact prior catalog digests, signers and serials. That list authenticates installed receipts only; an old signing key cannot publish additional catalogs. Starting a stream still verifies the saved package against its original signed manifest and module signature. Rolling back the application does not authorize a newer receipt or silently downgrade a plugin. If a newer enabled plugin prevents startup after rollback, restore the matching application or disable/remove that plugin before streaming. Third-party repositories do not use this release list.

The signed catalog binds the manifest to a version and artifact digest. Tsuki also verifies the artifact’s Ed25519 signature and checks that the signed operation really has the advertised ID and contract. Installation, updates, configuration and selections are local transactions: a rejected replacement does not overwrite the previous working one. Starting a managed stream rechecks the enabled programs locally **before contacting the host**; verification does not rely on the GUI preview, a live repository, or a previous success message. Each running session keeps the admitted in-memory operation. No download, script, DLL, archive extraction, or UI from a repository executes on the streaming path.

There is no universal add-on execution privilege. The signed repository contracts below carry fixed-size data only. A plugin can declare requirements and settings, but the host decides whether those settings, operating systems and combinations are meaningful for the compiled contract. For example, two filters cannot independently own the single luma lookup stage. Disable the conflicting plugin yourself; installing another plugin never changes an unrelated setting.

Repository publishers: see [build and sign a repository](../examples/plugins/README.md). Integrators: see the [launcher/backend protocol](plugin-protocol.md) for the commands and response format.

## Sign and try a video module locally

For development only, the original explicit per-invocation CLI is still supported. From the repo root, with OpenSSL 3, Python 3 and the built backend:

```sh
work=$(mktemp -d)
python3 examples/plugins/make-invert.py "$work/invert"
# Disposable example publisher. Keep real signing keys outside the client and package.
openssl genpkey -algorithm Ed25519 -out "$work/private.pem"
openssl pkey -in "$work/private.pem" -pubout -out "$work/publisher.pem"
openssl pkeyutl -sign -rawin -inkey "$work/private.pem" \
    -in "$work/invert/module.stream" -out "$work/invert/module.sig"
target/debug/tsuki plugins verify "$work/invert" "$work/publisher.pem"
scripts/make-video-fixture.sh "$work/clip"
SDL_VIDEODRIVER=dummy target/debug/tsuki video-fixture "$work/clip" \
    --post-process="$work/invert" --plugin-key="$work/publisher.pem"
```

Run the fixture again without flags: canonical decoded SHA-256 should be the
same, renderer-input SHA-256 different. Use the same flags with `stream`.
`--grayscale` remains an alias for `--post-process=core.grayscale`, with no key.
On Linux and Windows, `stream` accepts `--pad-map=DIR` alongside a video
filter using one trusted publisher key. If you also enable the built-in face
swap, it runs before the signed map. Pass `--managed-plugins` to include the
launcher’s saved selections. Compatible filters can run together with
`--grayscale`. An explicit exclusive claim prevents stacking.

Pass **your independently obtained publisher public key** (`PUBLIC KEY` PEM),
not a key supplied by the module itself and never a host pairing key. The CLI
verifies the exact bytes it uses, before contacting the host. A bad signature,
incompatible contract, reserved ID or invalid table fails the request. There is
no fallback to an unfiltered session after a rejected selection. Changing files
after startup does not change an active session. For the explicit directory flags, trust is for this invocation; repository policies apply only to the managed library.

## Package contract

A local directory contains `module.stream` and `module.sig` (raw 64-byte Ed25519
signature over **all** of `module.stream`). The module begins with three ASCII
lines, each terminated by LF (no CR or BOM):

```text
streaming-module/1
<contract>
<id>
```

IDs are 1–64 bytes, begin with a lowercase ASCII letter, and contain only
lowercase letters, digits, dots and hyphens. `core` and `core.*` are reserved.
The remaining bytes are the entire operation, with no trailing newline:

| Contract | Payload and execution |
| --- | --- |
| `post-process/luma-lut/1` | 256 byte outputs for 8-bit samples, then 1024 little-endian u16 outputs (0–1023) for 10-bit samples. Each index is the input sample. Maps only the decoded Y plane, before overlay/presentation; chroma and metadata stay unchanged. |
| `controller/face-map/1` | Four bytes, a permutation of `0,1,2,3` (A,B,X,Y). Byte *i* is the destination for physical face button *i*. For example `01 00 03 02` in hex swaps A/B and X/Y. Applied to primary gamepad reports on Linux and Windows after the local disconnect check and before mouse-mode translation. It cannot generate Start, reroute input, suppress disconnect, or retain a controller after the session ends. |

The bundled Southpaw 1.0.0 catalog entry lists only Windows. Linux users can install a controller map whose signed manifest includes Linux or use the explicit directory flag.

To make the unsigned face swap example in a Bash shell, then sign as above:

```sh
mkdir "$work/swap"
printf 'streaming-module/1\ncontroller/face-map/1\nexample.swap\n\001\000\003\002' > "$work/swap/module.stream"
```
