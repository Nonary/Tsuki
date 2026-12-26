# Plugins in Moonlight 7

Open **Settings → Plugins**. You don’t need to select a PC or pair a host.

- **Available:** Browse the bundled Moonlight Collection and plugins from repositories you add. Open a plugin for details. Installing adds it to your library **disabled**; it does not change playback on its own.
- **Installed:** Enable the plugins you want, adjust supported settings, install updates, or remove a plugin. Disabling keeps its installation and settings. Changes apply when starting a new real stream, not to the Demo PC animation or a stream already in progress.
- **Core:** See every core provider reported by this installation. Each row shows its name, version, identifier and contract. **Configure** appears when the provider offers settings. Core providers are selected by the application package.
- **Repositories:** Add the HTTPS address supplied by a publisher. Review the source before trusting it. Refresh a repository to see new versions; loss of connectivity does not turn off installed plugins. The built-in collection is shipped with the application and works offline.

**Installed → Included core plugins** lists [providers supplied by the package](core-plugins.md). Use **Settings → Video → VRR** for per-PC enablement and tuning. The timing graph line width is a plugin preference. **Settings → Diagnostics** shows the provider inventory. Presence in that list does not establish hardware compatibility.

Press **Ctrl+Shift+P** to open the host's plugin settings window from a Qt launcher. If the scene is missing, launch `Moonlight7 --plugin-settings` directly. You can add an ID such as `core.grayscale` to focus a page. Use **Defaults** and then **Save** to follow the provider's defaults again. Changes apply on the next use. A running game keeps its current settings.

## Multiseat

Enable **Multiseat** in **Settings → Plugins → Core** and reopen the library. On an Amaterasu host with managed RDP enabled and a verified device account, choose **More actions → Launch in isolated session**. The same console pairing opens a separate Windows desktop with its own display, sound and input. Reopen the same app within two minutes to resume. Save your work before leaving because the host signs out the desktop after the grace period. Hosts with shared Windows profiles alone remain console-only.

**Always launch in an isolated session** blocks Play when isolation is unavailable. Choose **Launch in console session** in the app’s options to override the preference once. An unavailable isolated launch or resume never redirects to the console. The legacy port applies only to independent hosts.

## Linux plugin sandbox

**Settings → Diagnostics → Sandboxed plugins** defaults to on. Restart Tsuki to apply changes. Turning it off gives every enabled native plugin, including unsigned filters, your normal filesystem access. Only use that comparison with code you trust.

The launcher and bundled providers share the client’s filesystem restrictions. Bundled code can still access client memory, devices, network connections and client data needed by its process. Keep the application package trusted. Each locally installed native filter runs in a separate worker with tighter restrictions. See [the boundaries and requirements](decisions/0008-plugin-sandbox.md).

To try an unsigned Linux `video-filter/1` shared library, open **Plugins → Available → Local filter** with the sandbox on. Copy a matching pair such as `levels.json` and `levels.so` to the folder shown. Select **Rescan**, choose the file and select **Install filter**. Review the plugin in **Installed** before enabling it. The worker receives decoded pictures and frame timing. Use a playback mode that supports CPU filters.

**Guest administrator** gives the local worker UID 0 in a private Linux user namespace after restart. It grants no host administrator rights. **GPU for local filters** defaults to **No GPU**. Select a PCI address to let local filters open that GPU’s render node on the next stream. A missing selection blocks startup of the filter. This setting leaves the viewer’s display GPU unchanged.

You can also import the existing example directly. The CLI accepts distinct filenames for the binding and library.

```sh
cc -shared -fPIC -Iclient/native examples/providers/levels.c -o target/levels.so
target/debug/moonlight-7 plugins manage install-native examples/providers/video-filter.json target/levels.so
target/debug/moonlight-7 plugins manage enable local.video-filter.levels
target/debug/moonlight-7 video-fixture client/assets/sweep-720p.h264au --managed-plugins
target/debug/moonlight-7 plugins manage uninstall local.video-filter.levels
```

## Storage and portability

The backend owns the library, configuration, repository pins and validated catalog cache. It stores core overrides in `core-settings-v1.json` next to the managed library, keyed by provider ID. Replacing a UI leaves these files in place. Windows uses the current user’s Local App Data; Linux uses `$XDG_DATA_HOME` (by default `~/.local/share`), including the private data home provided by Flatpak; macOS uses the user’s Application Support directory. The app-specific directory is `moonlight-7/plugins`. For a portable package, place `portable.dat` beside the backend executable. The plugin library then lives in the package’s `data/plugins`. All plugin references survive moving that directory tree together. This does not move host pairing identities. Relative XDG paths are ignored. Keep a portable installation on storage writable only by users you trust: signatures cannot protect locally saved repository approvals from someone who can replace both the application and its state. Managed directories reject links and reparse points rather than following them outside the data root.

## Trust and execution

The built-in repository is pinned in the backend. For an added source, HTTPS authenticates the server and the user decides whether to trust **that address and its signing identity**. A self-signed catalog fetched from an unfamiliar address is not official. Repository approval does not grant access to host pairing keys. Refreshes verify the catalog and its sequence; a new signing key needs authorization from the previously trusted key. Do not remove and re-add a source just to get past an unexpected identity change.

**Bundled releases and rollback.** Each backend ships one exact Moonlight Collection catalog for installs and updates. A newer backend can use a new signing key without invalidating installed plugins: it carries an approved release list of the exact prior catalog digests, signers and serials. That list authenticates installed receipts only; an old signing key cannot publish additional catalogs. Starting a stream still verifies the saved package against its original signed manifest and module signature. Rolling back the application does not authorize a newer receipt or silently downgrade a plugin. If a newer enabled plugin prevents startup after rollback, restore the matching application or disable/remove that plugin before streaming. Third-party repositories do not use this release list.

The signed catalog binds the manifest to a version and artifact digest. Moonlight also verifies the artifact’s Ed25519 signature and checks that the signed operation really has the advertised ID and contract. Installation, updates, configuration and selections are local transactions: a rejected replacement does not overwrite the previous working one. Starting a managed stream rechecks the enabled programs locally **before contacting the host**; verification does not rely on the GUI preview, a live repository, or a previous success message. Each running session keeps the admitted in-memory operation. No download, script, DLL, archive extraction, or UI from a repository executes on the streaming path.

There is no universal add-on execution privilege. The supported contracts below carry fixed-size data only. A plugin can declare requirements and settings, but the host decides whether those settings, operating systems and combinations are meaningful for the compiled contract. For example, two filters cannot independently own the single luma lookup stage. Disable the conflicting plugin yourself; installing another plugin never changes an unrelated setting.

Repository publishers: see [build and sign a repository](../examples/plugins/README.md). Integrators: see the [launcher/backend protocol](plugin-protocol.md) and validation and screenshots.

## Sign and try a video module locally

For development only, the original explicit per-invocation CLI is still supported. From the repo root, with OpenSSL 3, Python 3 and the built backend:

```sh
work=$(mktemp -d)
python3 examples/plugins/make-invert.py "$work/invert"
# Disposable example publisher. Keep real signing keys outside the client and package.
openssl genpkey -algorithm Ed25519 -out "$work/private.pem"
openssl pkey -in "$work/private.pem" -pubout -out "$work/publisher.pem"
openssl pkeyutl -sign -rawin -inkey "$work/private.pem" \
    -in "$work/invert/module.m7" -out "$work/invert/module.sig"
target/debug/moonlight-7 plugins verify "$work/invert" "$work/publisher.pem"
scripts/make-video-fixture.sh "$work/clip"
SDL_VIDEODRIVER=dummy target/debug/moonlight-7 video-fixture "$work/clip" \
    --post-process="$work/invert" --plugin-key="$work/publisher.pem"
```

Run the fixture again without flags: canonical decoded SHA-256 should be the
same, renderer-input SHA-256 different. Use the same flags with `stream`.
`--grayscale` remains an alias for `--post-process=core.grayscale`, with no key.
Windows `stream` also accepts `--pad-map=DIR`; it can be combined with a video
filter using one trusted publisher key. It cannot be combined with the built-in
face swap. These explicit developer flags are separate from the managed library. Pass `--managed-plugins` to test the launcher’s persisted selection instead.

Pass **your independently obtained publisher public key** (`PUBLIC KEY` PEM),
not a key supplied by the module itself and never a host pairing key. The CLI
verifies the exact bytes it uses, before contacting the host. A bad signature,
incompatible contract, reserved ID or invalid table fails the request. There is
no fallback to an unfiltered session after a rejected selection. Changing files
after startup does not change an active session. For the explicit directory flags, trust is for this invocation; repository policies apply only to the managed library.

## Package contract

A local directory contains `module.m7` and `module.sig` (raw 64-byte Ed25519
signature over **all** of `module.m7`). The module begins with three ASCII
lines, each terminated by LF (no CR or BOM):

```text
moonlight7-module/1
<contract>
<id>
```

IDs are 1–64 bytes, begin with a lowercase ASCII letter, and contain only
lowercase letters, digits, dots and hyphens. `core` and `core.*` are reserved.
The remaining bytes are the entire operation, with no trailing newline:

| Contract | Payload and execution |
| --- | --- |
| `post-process/luma-lut/1` | 256 byte outputs for 8-bit samples, then 1024 little-endian u16 outputs (0–1023) for 10-bit samples. Each index is the input sample. Maps only the decoded Y plane, before overlay/presentation; chroma and metadata stay unchanged. |
| `controller/face-map/1` | Four bytes, a permutation of `0,1,2,3` (A,B,X,Y). Byte *i* is the destination for physical face button *i*. For example `01 00 03 02` in hex swaps A/B and X/Y. Applied to Windows viewer gamepad reports after the local disconnect check and before mouse-mode translation. It cannot generate Start, reroute input, suppress disconnect, or retain a controller after the session ends. |

To make the unsigned face swap example in a Bash shell, then sign as above:

```sh
mkdir "$work/swap"
printf 'moonlight7-module/1\ncontroller/face-map/1\nexample.swap\n\001\000\003\002' > "$work/swap/module.m7"
```
