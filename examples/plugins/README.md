# Publish a plugin repository

A repository is a static HTTPS directory, not an executable plugin server. This example builds one containing **Luma Negative**, a signed 8/10-bit video filter. You need Python 3.9+, OpenSSL 3 or later, and a private Ed25519 signing key that **you** control. No signing key is included here. Neither building the client nor installing a plugin requires a private key.

Upload `tsuki-plugins.zip` from the example below as a GitHub release asset. Publish the fingerprint separately. Mark preview builds as prereleases in GitHub. Increment the catalog serial across both channels, keeping plugin versions monotonic. If the release includes multiple ZIPs, give just one a name containing `tsuki`. A flat release containing `index.json` and each digest-named `.stream` and `.sig` file also works and takes precedence.

## Build a release

Run these commands from the project root in a POSIX shell. Set `KEY` to an **existing off-tree** private key; keep it away from the checkout, web root, CI logs and host-pairing credentials. For production, use a dedicated, backed-up repository key. `publish.py` invokes OpenSSL with a filename, not a key or password on the command line.

```sh
KEY=/secure/offline/fieldwork-ed25519.pem
work=$(mktemp -d)
mkdir "$work/modules"
python3 examples/plugins/make-invert.py "$work/modules/example.invert"
python3 examples/plugins/publish.py \
  --key "$KEY" --serial 1 \
  --catalog examples/plugins/example-catalog.json --modules "$work/modules" \
  --release-zip "$work/tsuki-plugins.zip" "$work/site-1"
```

The last command prints the SHA-256 fingerprint of the **raw** 32-byte Ed25519 public key. The release ZIP contains the same public files as the site directory.

```text
site-1/
  index.json
  artifacts/
    <64 lowercase hex SHA-256 digits>.stream
    <same digest>.sig
```

To create your own collection, copy `example-catalog.json`, choose your own publisher and stable lowercase plugin IDs (never `core.*`), and supply `<id>/module.stream` for each stable descriptor. To offer a preview alongside it, add a second descriptor with the same ID, a newer version such as `1.1.0-rc.1` and a separate `<id>/pre-release.stream` file. Each channel accepts at most one entry per ID. Set real names, concise descriptions, fuller plain-text details, a symbolic icon, a category and a semantic version. No file paths or remote artwork links are taken from the catalog. Use `platforms: []` for a portable luma LUT or `["linux", "windows"]` for a controller map supporting both platforms. Use `source` to identify each plugin by its GitHub repository or JSON binding. Declare required and optional GitHub URLs as version maps in `dependencies` and `optionalDependencies`. Each managed operation still accepts a single data plugin.

[`make-collection.py`](make-collection.py) demonstrates both operation contracts, including a **strength** setting (`kind: "integer"`, 0–100) for a LUT. 0 is identity; 100 is the full signed curve. Do not declare settings the host cannot bind to a real operation. See the [package contract](../../docs/plugins.md#package-contract) for module header and payload layouts. The publisher checks these two v1 layouts; the client's catalog validator is authoritative for compatibility.

## Review a local release

Preview a ZIP by its absolute path. Compare `preview.fingerprint` with the independently published key fingerprint. After verifying the publisher, use `preview.pin` from that response to select the exact release you reviewed. Installation leaves the plugin disabled.

```sh
target/debug/tsuki plugins manage preview "$work/tsuki-plugins.zip" zip
target/debug/tsuki plugins manage install-release "$work/tsuki-plugins.zip" zip "$REVIEWED_PIN" example.invert
target/debug/tsuki plugins manage enable example.invert
```

By default, `zip` lists only stable versions. To opt in to previews, use `zip-prerelease` for both review and installation. For a GitHub release, replace the ZIP path with the repository URL and use `stable` or `prerelease` in both commands. GitHub selects a published release of the requested type before checking its signed catalog.

With previews enabled, the highest signed version for each plugin wins, even if that version is stable. Review shows one candidate per ID. The pin includes the channel choice. Installation saves the choice for that plugin and source only. Switching back to stable never downgrades a newer installed preview.

## Deploy and trust

1. Upload **the contents** of `site-1/` under a dedicated path such as `https://plugins.example.org/fieldwork/`. Preserve bytes: no text-mode uploads or rewriting JSON string values. Serve the artifacts first and replace `index.json` last. For subsequent releases keep previous content-addressed artifacts so installed snapshots aren't stranded. Do not publish keys, the source directory or the parent temporary directory.
2. Give users the **base address**, not `index.json`. Use HTTPS directly, with no redirection, credentials, query or fragment. Use plain URL-safe path segments; no percent-encoded slashes, dot segments or parent paths. The service needs no client cookies or tokens.
3. Give users the fingerprint by an **independent authenticated channel**. The fingerprint in the preview proves what key the server is *presenting*, not that the server is the publisher they intended. They should compare all digits before trusting. Adding a repository does not enable any plugin. Install and enable are separate choices.

For the equivalent backend flow after the files are served:

```sh
base=https://plugins.example.org/fieldwork/
target/debug/tsuki plugins manage preview "$base"
# Compare the returned fingerprint with the publisher's independent fingerprint.
target/debug/tsuki plugins manage trust "$base" "$VERIFIED_FINGERPRINT"
target/debug/tsuki plugins manage install "$base" example.invert
target/debug/tsuki plugins manage enable example.invert
# To undo:
target/debug/tsuki plugins manage disable example.invert
target/debug/tsuki plugins manage uninstall example.invert
```

## Updates and planned key rotation

Build into a **new directory** for every release. Advance `--serial` whenever any catalog byte or key changes; a client that has seen a later serial will not accept an older one. An unchanged serial is for replay of the exact same signed catalog under the same key, not a way to correct published metadata. Bump the plugin's `version` for a plugin update: refresh rejects a lower version or a changed module digest for an existing version. Rebuild with the same inputs, serial and key for byte-identical output. Users refresh the repository before choosing updates; installed artifacts need not be fetched to start a stream.

For a planned rotation, set `--key` to the **new** Ed25519 private key, add `--previous-key /secure/offline/previous-ed25519.pem`, and advance the serial. This emits both new-key signatures and an explicit old-key authorization. Publish the new fingerprint independently. Unchanged module bytes have the same digest but a different signature: a client with the previous catalog must refresh before a new installation of such a module. Keep the transition authorization available while clients move from the preceding key. Clients that miss an intermediate rotation may require explicit, independently verified trust again. If the old key is lost or compromised, do not present an unsigned replacement as a trusted rotation.

### Signed wire format (schema 1)

- `index.json` contains `key` (raw 32-byte Ed25519 public key, lowercase hex), `signature` (64-byte Ed25519 signature, lowercase hex), `catalog` (**a JSON string**, not a nested object), and optionally `rotation` (64-byte signature, lowercase hex). Caps: 512 KiB envelope and 256 KiB catalog text.
- Sign the exact UTF-8 bytes of the decoded `catalog` string. There is **no canonicalization**, pre-hash, BOM or implicit final newline. The JSON *inside* that string is `{schema:1, serial, name, description, plugins:[...]}`. The signature authenticates all descriptor fields, including `sha256`.
- `artifacts/<sha256>.stream` is the complete data-only module (up to 2,560 bytes); hash **all** bytes, header included. `artifacts/<sha256>.sig` is **64 raw binary bytes**, not hex/PEM, signed by the same Ed25519 key over that same complete module.
- `rotation`, when provided, is signed by the **old** Ed25519 key over the ASCII bytes `tsuki-repository-key-rotation/v1`, followed by one NUL byte and the **raw 32 bytes** of the new public key. No hex, newline or prefix length is added. The new key still signs the new catalog and modules. Keep keys separate across repositories.

## Audit the built-in collection

The SDK’s `streaming-client-plugins` crate embeds the official `streaming:collection` source at build time. It does not fetch this example repository or contact any server. For the bundled serial 2 release, the pinned raw Ed25519 public key has SHA-256 fingerprint `215e4230c3f0c6cb049d535b3246dcd2d34d655351dafc9c2e6100035bae94f1`. The signing key was ephemeral; there is no private key to recover or use. A future official release requires a deliberate client build and review of its pin and signed assets, not a network re-key.

For a future **official application release**:

1. Advance the bundled catalog serial (never reuse one), bump changed plugin versions, and sign the catalog and modules with the chosen release key. Update `sdk/plugins/assets/plugin-collection/` with the reviewed assets, release public key and `embedded.rs` bindings. This is an app release, not an HTTPS repository refresh; it does not need the previous release’s private key.
2. **Append** the reviewed tuple to `sdk/plugins/src/plugins/repository/releases.rs`: catalog serial, raw signer public key (32 bytes, lowercase hex), and SHA-256 of the exact UTF-8 `catalog` string inside `index.json`. Do not hash the envelope, parse and reserialize the catalog, or append a newline. For example, after independently verifying the signed assets, print the digest with:

   ```sh
   python3 -c 'import hashlib,json; e=json.load(open("sdk/plugins/assets/plugin-collection/index.json",encoding="utf-8")); print(hashlib.sha256(e["catalog"].encode("utf-8")).hexdigest())'
   ```

3. Keep all approved past tuples intact, in strictly increasing serial order. Run `cargo test --manifest-path sdk/plugins/Cargo.toml --locked --offline --lib plugins::repository::` and audit the artifacts and signatures before distributing the new backend. The latest tuple must match the current embedded bundle. Older tuples are for verifying already-installed receipts **only** and never supply an installation source. Omitting a historical tuple explicitly withdraws those receipts' authority; a release introducing revocation must provide migration guidance. An older application cannot trust a future receipt on rollback. Neither a network response nor edited local state can extend the list. This mechanism does **not** waive previous-key authorization for third-party repositories.

`python3 examples/plugins/test-publishing.py` regenerates the three unsigned modules, checks descriptors and hashes against the bundled catalog, and verifies its signatures with OpenSSL against the compiled pin. It also builds and verifies an independent example repository and a planned key rotation using disposable off-tree keys. The tests require no network or client state.
