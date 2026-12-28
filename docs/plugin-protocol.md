# Launcher ↔ plugin manager

Tsuki uses the SDK’s `streaming-plugins` manager through `streaming-client`.
Apps with their own streaming code can pass the command and arguments below
directly to [`Manager::request`](../sdk/plugins/src/lib.rs) in Rust or
[`m7_plugins_request`](../sdk/client/include/plugin_manager.h) in C.
These calls return one result without CLI progress records. The
[standalone viewer](../sdk/examples/plugin-only/README.md) shows how to apply
the selection in an existing frame loop.

The launcher starts its companion backend directly (argument vector, no shell):
`moonlight-7 plugins manage COMMAND [ARG ...]`. Each invocation does **one**
operation. The launcher associates events with that request's action and target;
the backend does not maintain a GUI session. CLI examples below use shell quoting
only to show argument boundaries.

| Command and arguments | Effect / success payload |
| --- | --- |
| `state` | Read, check installed packages, return `state`. No network. |
| `preview ADDRESS` | Fetch and verify the signed index without trusting its key or saving it; return `preview`. |
| `trust ADDRESS FINGERPRINT` | Fetch again; add only if the fingerprint matches and this address is not already trusted. |
| `refresh REPO` | Check this trusted repository for a newer index. Do not install updates. |
| `remove-repo REPO` | Remove a third-party repository with no installed plugins. |
| `channel ID REPO stable` / `channel ID REPO pre-release` | Save the channel for this plugin and repository. The change applies to future installs and updates. |
| `install REPO ID` | Install a compatible package, initially disabled. |
| `update ID` | Install a strictly newer version from this plugin’s trusted source. Keep settings and selection or reject the change. |
| `enable ID` / `disable ID` | Change the saved selection for subsequent streams. |
| `save-settings ID REVISION JSON` | Replace one page’s overrides with a JSON object. Pass `{}` to restore defaults. |
| `choose CLAIM ID` | Pick the plugin for one entry of `state.choices`. Both values come from that entry. If it is no longer there, this returns `stale_settings` and saves nothing. |
| `configure ID '{"strength":60}'` | Legacy managed-only write without an edit revision. |
| `uninstall ID` | Remove the package and its saved settings. |

`REPO` is the exact canonical `address` returned in a repository row (including
the trailing `/` on HTTPS base URLs). `moonlight:collection` is the local,
client-pinned repository. `FINGERPRINT` is 64 lowercase hex characters: SHA-256
of the raw Ed25519 public key, **not** an artifact digest. Confirm it via a
separate trusted channel before `trust`. Addresses are limited to 2,048 UTF-8
bytes, IDs to 64, configuration JSON to 16 KiB; argument counts are exact.

## Framing

Stdout is compact UTF-8 JSON Lines. Up to 32 progress lines precede one terminal
line. Line length including LF is at most 4 MiB, total output less than 5 MiB.
For example, a phase event is `{"phase":"verifying"}`. The `phase` is one of
`downloading`, `verifying`, `installing`, `synchronizing`, `saving`. Optional
integer `percent` (0–100) describes that phase; absent means indeterminate.
Progress is not evidence of a committed change.

Every terminal has boolean `ok`, a machine-readable `code`, and a short,
plain-text `message`. `ok:true` uses `code:"ok"` and carries a complete local
`state` after a mutation; the one exception is `preview`, which carries a
repository row instead. `ok:false` carries neither: keep the last complete
snapshot, not a partial or speculative inventory. For example:

```json
{"ok":false,"code":"no_update","message":"There is no newer version in the trusted index. Your installed version was kept."}
```

Handled failures are application results (process exits **0**). A missing,
malformed or truncated terminal line, extra stdout, abnormal exit, or timeout
is a transport error. In that case read `state` before retrying a mutation: a
child can exit after persistence but before delivering the snapshot. Never use
stderr as a primary UI message.

## Snapshot fields

`state` contains arrays `repositories`, `installed`, `available`, `providers`, `choices` and the `settings` object.

`choices` lists what [several providers want and only one can control](core-plugins.md#run-several-plugins-together). It is empty for most users. Older backends omit it. Each entry has:

* `claim`, the key for `choose`, and `title`, its name in plain text
* `options`, each with an `id` and `runs`: what would run after picking it, front first
* `active`, what runs now, front first
* `needed`, true until the user has picked

String values, including publisher text and repository addresses, are **plain
text**, never HTML, filenames, executable commands or remote image sources.
Do not parse display strings to control operations. Allow newly added fields.

* `repositories[]` and `preview`: string `address`, `name`, `description`,
  `fingerprint`, `status`; boolean `official`; integer `pluginCount`, `serial`.
  `status` is “Built in”, “Trusted”, or “Not trusted” for a third-party preview.
  It describes the source in this operation, not connectivity or publisher vetting.
* `installed[]` and `available[]` expose manifest strings `id`, `name`,
  `description`, `details`, `publisher`, `version`, `icon` (symbolic local
  glyph key), `category`, `contract`, `sha256`, `min_version`; string arrays
  `platforms`, `dependencies`, `conflicts`; and array `settings`. A setting has
  strings `key`, `label`, `help`, `kind`; JSON `default`; integer-or-null
  `min`, `max`; string array `choices`. Unknown setting kinds are not executable.
  The `config` object contains the effective external settings, including defaults.
* Both installed and available rows include `channel`. The default `stable`
  excludes SemVer previews. With `pre-release`, the highest version across
  both channels wins. A preview-only package stays visible on Stable with
  `installable` set to false. Switching back never downgrades an installed
  package. Removing a repository clears its channel choices.
* Both plugin row types include strings `repo` (canonical address), `repoName`,
  `status` (display label), `reasonCode`, `reason`, `conflictingPreference`;
  booleans `enabled`,
  `compatible`, `installable`, `configurable`. Empty `reasonCode` and `reason` mean no known
  local issue. `compatible` assesses this build and the saved selection;
  `installable` means a new install may be attempted even if a conflict or
  missing dependency prevents enabling it yet. Describe the exact block with
  `reason`, which may name a conflicting or missing plugin. `configurable` means
  the verified installation has supported settings, regardless of enable conflicts.
  `conflictingPreference` (`grayscale`, `faceSwap`, or an empty string) names
  the built-in preference occupying this operation’s slot, not its current
  value. The launcher can describe a preference conflict without knowing the
  underlying operation contracts.
* `packageStatus`: `not_installed` (index verified, package not yet admitted),
  `verified` (the **installed** bytes, digest, signature and signed identity
  checked locally), or `damaged` (not usable; offer removal). Approval does not
  authorize native code. `enabled` is the saved preference, **not** proof of
  successful admission to an active stream. On a corrupt state/index that
  cannot be safely projected the command fails rather than inventing rows.
* Updates: boolean `updateAvailable`, string `latestVersion`, boolean
  `updateCompatible`, string `updateReason`. Versions are compared by SemVer
  precedence **within the installed source**. `latestVersion` is the newer
  catalog version when there is one, otherwise the row's own version. When an
  update exists, `updateCompatible` considers local platform, preserved config
  and selection (when enabled); `updateReason` explains known blocks. Admission
  on update still rechecks download integrity and the entire changed state.
* Available entries exclude all installed IDs. Different repositories may
  advertise the same **uninstalled** ID; key such rows by `(repo,id)`.
* `providers[]`: `id`, `name`, `contract` strings and a boolean `packaged`.
  `version` is the implementation release string: the backend build version for
  linked components, or the plugin binding’s own SemVer for a package slot. It
  is omitted when unreported, never inferred from `contract`.
  Compiled-in providers have `packaged:false` (also the default for older
  backends). For package slots, `true` means the local binding matches the
  contract and its artifact is present; inventory does not execute it, test the
  ABI or imply an active session/device. The Core tab lists all providers. Packaged providers also appear under
  Included core plugins in the Installed tab. `core.*` IDs are not accepted by
  repository plugin mutation commands.

## Portable plugin settings

The optional `state.settings` object uses `contract: "plugin-settings/1"` and an array `pages`. A page belongs to a selected package provider, linked module, or locally verified and supported installation. Disabled installations can offer settings. Available catalog entries, damaged installations and providers without fields cannot. Older backends omit this object.

```json
{
  "contract": "plugin-settings/1",
  "pages": [{
    "id": "core.grayscale", "name": "Grayscale", "contract": "post-process/1",
    "revision": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
    "invalid": false, "config": {"strength": 35}, "overridden": ["strength"],
    "settings": [{
      "key": "strength", "kind": "integer", "label": "Desaturation (%)",
      "help": "Applies when Grayscale is on. At 100% all color is removed.",
      "default": 100, "min": 0, "max": 100, "choices": []
    }]
  }]
}
```

1. Find the page by `id`. Preserve its opaque `revision` for the whole edit. Render `settings` in order, using `config` for effective values. `name`, `label`, `help` and choice strings are plain text. There are no QML paths, scripts or callbacks in this protocol.
2. A page has 1–32 unique keys matching `[a-z][a-z0-9_-]{0,63}`. A label has up to 128 UTF-8 bytes and help up to 1,024 bytes. Values and defaults use exact JSON types. An `integer` has inclusive signed 32-bit `min` and `max`. A `boolean` is true or false. A `choice` is a member of 1–32 distinct strings of up to 128 bytes each. Unused bounds are null and unused choices are empty. Never coerce a string or float to an integer.
3. Form a complete overrides object from the keys in `overridden` and the corresponding effective values. Apply the user's edits. Omit a key to follow the provider's default, or include it to pin even the current default. If `invalid` is true, an old override no longer validates. The displayed values are defaults for review. Require an explicit save or reset before the module can use them.
4. Pass the owner ID, original page revision and overrides object as separate arguments to `plugins manage save-settings`. The backend rechecks ownership, admission, schema and overrides under the writer lock. A save affects one owner only and never enables a plugin. On `stale_settings`, refresh and let the user review the new page. On `bad_config`, keep the draft. Never retry an ambiguous write automatically.

The page revision is independent of an installed row’s stream revision. The page token includes the exact saved overrides and owner declaration. Changing another plugin, swapping the launcher or disabling the installation does not invalidate an unchanged page. Only `save-settings` accepts a configurable `core.*` ID. The implementation examples are [Python](../sdk/client/examples/providers/settings.py) and [Qt](../examples/providers/launcher/Main.qml).

## Failures and running installations

Common failure codes: `bad_address`, `offline`, `bad_catalog`, `bad_signature`,
`key_changed`, `stale_catalog`, `already_trusted`, `unknown_repo`, `repo_in_use`,
`built_in`, `invalid_package`, `damaged_package`, `source_conflict`, `not_available`, `not_installed`,
`already_installed`, `no_update`, `incompatible`, `dependency`, `conflict`,
`in_use`, `bad_config`, `stale_settings`, `busy`, `limit`, `storage`, `corrupt_state`,
`invalid_request`, `failed`. Primary messages remain safe even for unexpected
library errors. Do not infer signature success, an update, stream activity or a
trust change from a progress label or human-readable message.

Verified installed rows with valid configuration also expose `revision`, an
opaque 64-character lowercase hexadecimal equality token. Available, damaged
or misconfigured rows have no revision. The token binds the admitted source
address and signer, signed manifest (including artifact digest), and effective
configuration. It does not depend on whether the package is enabled, the
latest catalog serial or an explicit override equal to its default.

On the separate `--launcher-pipe` stream connection, after native startup
and immediately before `live media connection started`, the child reports
`ui-plugins [{"id":"…","name":"…","revision":"…"}]` (compact JSON; `[]` for
no managed operations). Each name is pinned plain text. Only an exact ID and
revision match identifies an installed row as the one in that stream; use
the report's name for session diagnostics, never a replacement row's name.
This report is ephemeral; it contains no source addresses or setting values.
