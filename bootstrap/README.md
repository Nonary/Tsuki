# Frozen desktop bootstrap v1

Windows and Linux x64 prereleases use an Ed25519 application authority separate from plugin and module keys. A 1.0.8 installation needs one baseline upgrade to acquire this verifier. The installed bootstrap and the seed remain untouched during subsequent application upgrades. Keep the original bootstrap bytes in the release archive. The packaging tool checks them against [frozen.json](frozen.json).

## Update an existing installation

The trusted launcher starts the signed updater on a scheduled core update report when the user has selected **Pre-Release** and automatic installation. A custom module configuration disables this integration. The updater limits scheduled requests to once every six hours. The initial core channel on Linux can be Stable. Select Pre-Release in the launcher or use the installed backend command below to opt in.

```sh
./tsuki modules updater channel pre-release
./tsuki generation check
./tsuki generation update
./tsuki generation status
```

On Windows run the same commands with `tsuki.exe`. For offline delivery, unpack the matching generation ZIP into a fresh folder. Append that folder to the check and update commands. An operator may also set `TSUKI_RELEASE_FEED` to a local directory or HTTPS base. No scene or plugin supplies a key, path or command. The bootstrap also supports `generation stage DIRECTORY` if the replaceable network client cannot start.

Wait for the next idle launch. The bootstrap checks every file, runs the backend fixture and offscreen launcher, then selects the whole generation. A failed or interrupted trial retains the last working selection. Use `generation rollback` while closed to cancel a pending update or revert to the previous generation. The highest accepted sequence survives rollback. An expired offer cannot be staged, and a verified installed generation remains usable offline.

## Release procedure

Use the existing application and runtime builds. Keep Qt, Rust, the launcher permission broker, the updater and all runtime files in one signed inventory. The existing independently updated plugins and providers still go through their own approval and sandbox paths. The frozen bootstrap has no network dependency. Use the release qualification build only to create a new baseline. Use the transport build for routine updater changes.

```sh
cd bootstrap
cargo build --locked --release --target "$target" --bin tsuki-boot --bin tsuki-ui-boot
transport_target="$target"
if [ "$target" = x86_64-unknown-linux-gnu ]; then
    transport_target=x86_64-unknown-linux-musl
fi
cargo build --locked --release --target "$transport_target" --features transport --bin tsuki-update
```

Use the musl Rust target and matching C headers for the standalone Linux transport. Keep the frozen GNU bootstrap unchanged. Static glibc can crash during hostname resolution on desktops with loadable NSS providers. Verify both installed `generation check` and `generation update` against the GitHub feed without an override before distributing setup. Local staging alone cannot test name resolution, HTTPS or GitHub redirects.

The baseline used Linux GNU with static CRT and Windows GNU with windres. Preserve the per-platform frozen executables when adding the current updater to the packaging input. Keep the signing credential outside the checkout. Supply its protected file path to the signer. The public anchor is [pre-release.pub](pre-release.pub). Use a separate authority for Stable.

From the Tsuki root, create a feed without running any installer builder. Supply a clean image with the original executable names and the complete runtime. On Linux include the SDK portable runtime wrapper as launch and the Tsuki desktop script as desktop. On Windows include the CRT, Qt and peer worker before signing. Keep profiles, caches, portable.dat and machine maintenance programs out of the image.

```sh
python3 -B packaging/frozen.py linux "$image" --version "$version" \
  --bootstrap "$bin" --sequence "$sequence" --signing-key "$credential" --feed "$feed"
```

Use `windows` for Windows. Sequence 3 is used for Linux and sequence 2 for Windows. Choose a new, strictly increasing sequence. The feed contains generation.v1 and image.bin. The production transport reads these two files from the GitHub release tag `process-v1-pre-release-PLATFORM` in Nonary/Tsuki-Modules, with PLATFORM equal to linux-x64 or windows-x64. Stage the payload before exposing metadata. Neither a mismatched pair nor a module key can select code. The feed expires after 90 days. Keep the installer and signed image together for archival verification.

## Qualification

Run `cargo test --locked -p streaming-bootstrap` in sdk/modules. Build isolated binaries with the qualification feature and TSUKI_TEST_PUBLIC_KEY set to a disposable public key in hex. Sign the seed and a newer image with the matching test credential and pass its public key file as --qualification-key. Use the test-only build in an isolated profile. Never use the release signer for invalid fixtures.

```sh
python3 -B bootstrap/qualify.py "$installed_baseline" "$newer_feed"
```

This test executes real application files and changes the test store. Use a disposable portable folder on Windows. It checks staging, launch, rollback, replay protection and every immutable installation file. The installation account owns the state directory. Windows portable installations keep it inside data/.generations, other Windows installations under LOCALAPPDATA/Tsuki/v1 and Linux under XDG_STATE_HOME/Tsuki/v1. The mutable store is outside the immutable installation inventory. A full image is downloaded and materialized each time. Reserve space for the seed, existing generations and candidate. The v1 store retains old generations. A new trust anchor or bootstrap ABI needs a new baseline.
