# Tsuki

Licensed under the [GNU General Public License, version 3 only](LICENSE.md).

Tsuki is a game streaming client for desktops and handhelds. It’s the successor to the Moonlight VRR fork, built on a new codebase. A Qt Quick launcher connects to a Rust backend for pairing, playback and input.

## Universal setup for Windows and Linux x64

| Platform | Evergreen installer |
| --- | --- |
| Windows | [TsukiSetup.exe](https://github.com/Nonary/Tsuki/releases/latest/download/TsukiSetup.exe) |
| Linux | [TsukiSetup.run](https://github.com/Nonary/Tsuki/releases/latest/download/TsukiSetup.run) |

Reuse the same installer to check for newer versions. **Stable** includes final releases. **Pre-Release** also includes betas. Choose **Use bundled version** for offline setup.

## Install on Windows x64

Open **TsukiSetup.exe** and choose how to install Tsuki.

- **All users** installs Tsuki for everyone on this PC. Change the folder or desktop shortcut before installing. Expand **Advanced** to manage private-network firewall rules and optional installer updates.
- **Portable** unpacks Tsuki into an empty folder. Open **UI\Tsuki.exe**. Move the whole folder, including **data** and **portable.dat**, to keep your settings. Pairings stay with the Windows user on each device. Portable leaves Windows shortcuts and firewall rules alone.

Core modules and eligible installed plugins update automatically by default while Tsuki is open, without an administrator prompt. **All users** can reuse public downloads in `%ProgramData%\Tsuki-Downloads`. Each account verifies the files and keeps its own active versions and settings. **Portable** keeps updates and settings in the package’s **data** folder and skips the shared cache.

Open Tsuki and select the PC running [Amaterasu](https://github.com/Nonary/Amaterasu/releases).

- **Settings → About → Core module updates** lets you change the channel or stop automatic module updates. Changing the channel also updates the installer preference for All users if automatic installer updates are enabled. If prompted, select **Manage Tsuki and module updates** to open the built-in launcher.
- **Settings → Plugins**: choose **Install or manage plugins** if shown. Browse **Available** or [review a signed ZIP or GitHub release](docs/plugins.md#install-a-release). New plugins start disabled. Change automatic plugin updates in **Installed**.
- **Settings → Advanced → Tsuki update channel** controls application notices separately. Open **About** to download a newer installer. This is separate from automatic installer upgrades.
- New **All users** installations enable automatic installer upgrades after a clean exit for the installing account by default. Use **Start → Tsuki updates** to choose **Pre-Release** for betas, **Stable** for final releases, or **Off** to disable upgrades. Only [immutable releases with verified digests](sdk/modules/updates/windows/README.md) are eligible. Approve Windows elevation if prompted.

**Upgrading from Windows Beta 1–3?** Close Tsuki and run [TsukiSetup.exe from Beta 4 or later](https://github.com/Nonary/Tsuki/releases) once. Earlier installer helpers cannot complete the automatic upgrade. You do not need to uninstall or reset your module choices.

## Install on Linux x64

From the download directory, run the following as your desktop user. On SteamOS, switch to Desktop Mode first.

```sh
chmod +x TsukiSetup.run
./TsukiSetup.run
```

Setup bundles its own runtime and requires unprivileged user namespaces. Run `./TsukiSetup.run --check` for an offline compatibility test. Run setup again to upgrade, repair or remove the app. See the [Linux setup guide](packaging/linux/setup/README.md) for requirements.

## About Tsuki

The rewrite makes it possible to try new ideas without maintaining a separate fork. A [frame pacing plugin](docs/core-plugins.md) can change when frames appear on screen while keeping the existing decoder and renderer. You can even replace the entire streaming protocol.

**When does Tsuki use `moonlight-common-c`?** Tsuki [chooses a transport](https://github.com/Nonary/Streaming-SDK/blob/main/runtime/stream-providers.md#choosing-a-gamestream-transport) for each session. Standard GameStream and Sunshine sessions use the unmodified library. When a compatible host supports a requested extension such as PyroWave or capture timing, Tsuki uses its own transport for session negotiation, video, audio and input.

[Launcher guide](ui/windows/README.md) · [Screenshots](docs/ui-captures/README.md) · [Linux build guide](docs/linux-runbook.md) · [Bazzite setup](docs/bazzite.md) · [Windows dependencies](docs/windows-media.md)

![Tsuki game library](docs/ui-captures/tsuki/library.png)

Run `tsuki modules list` to see independently updatable components. The [SDK module guide](https://github.com/Nonary/Streaming-SDK/tree/main/modules) covers signing, rollback and building the modular Linux client with `sdk/modules/distribution.py`.

Developers can use [isolated plugin groups](sdk/groups/README.md) with `tsuki plugins peers-v1` on Linux and Windows. Each group runs only for the lifetime of that command.

## Update components

On Linux and Windows, keep the sandbox enabled. Open **Settings → About → Core module updates** or use the commands below. Automatic installation is the default for the built-in GitHub channels. Saved choices take precedence. Changes apply the next time the component opens. Restart the launcher for a new scene.

```sh
tsuki modules updater status
tsuki modules updater policy install
tsuki plugins check-workers
tsuki modules updater rollback client.worker.vrr
```

The last command rolls back only the frame pacing worker. To reach the built-in settings while using an updated scene, press **F10** outside a stream or run `tsuki-launcher --bundled-launcher`. The [SDK guide](sdk/modules/README.md#sandboxed-client-updates) describes which changes need a new app and how to ship the underlying media libraries separately.

## Get the source

```sh
git clone --recurse-submodules https://github.com/Nonary/Tsuki.git
cd Tsuki
```

After pulling changes in an existing checkout, run `git submodule update --init --recursive` to load the [Streaming SDK](https://github.com/Nonary/Streaming-SDK) revision pinned by this repository.

The [Tsuki entry point](client/src/main.rs) configures the [Streaming SDK runtime](sdk/runtime/README.md). The launcher stays in Tsuki. Stage the entire SDK when building offline, including `sdk/plugins` and its bundled collection. Run `cargo test --manifest-path sdk/runtime/Cargo.toml --workspace --locked` for backend tests.

## Build and run locally

Tsuki uses a new profile and plugin format. Pair your hosts again, reapply launcher settings and install plugins built for Tsuki. Previous profiles are left untouched.

Start with the [native dependencies and pinned checkouts](docs/linux-runbook.md#local-build-and-offline-checks). The commands below assume the Cargo dependencies are already cached.

```sh
cargo build --workspace --locked --offline
target/debug/tsuki --help
target/debug/tsuki fixture
```

Use [Settings → Plugins](docs/plugins.md) to discover, install and manage signed extensions. Normal streaming needs no repository plugins. [Core providers](docs/core-plugins.md) let developers replace the streaming protocol, launcher, decoder, renderer, filters, pacing, input mapping, gamepads and audio output. [Try a replacement UI and native filter](examples/providers/README.md) using the same backend-owned settings pages.

Tsuki uses the SDK’s [`streaming-client-plugins` manager](sdk/plugins) through `streaming-client-runtime`. Apps with their own player can [register existing implementations directly](sdk/plugins/README.md#let-plugins-call-or-replace-an-existing-implementation). The [standalone C example](sdk/examples/plugin-only/README.md) keeps its transport, decoder and frame loop while a packaged plugin wraps or replaces the viewer’s filter. Apps using the full player can register providers at startup with `Application::initialize_with_plugins`.

See [command-line entry points](docs/cli.md) for assisted Windows commands and catalog output.

| Project record | What it answers |
| --- | --- |
| [Architecture](docs/architecture.md) | Which parts of Vibeshine 3.0 carry over, who owns them and where the behavior is documented |
| [Built-in PyroWave compatibility](sdk/runtime/streaming/README.md) | Host offers, supported profiles and packet handling |
| [Client fork feature catalog](docs/client-forks.md) | Original 76 cases and their SDK or engine requirements |
| [Streaming protocols](docs/stream-providers.md) | Host and session providers, stream I/O and a standalone C example |
| [Client SDK extensions](docs/sdk-extensions.md) | Provider-defined streams, package API examples and the 38-case implementation map |
| [Decision 0001](docs/decisions/0001-session-and-hooks.md) | Why the session owner and per-operation hooks have different powers |
| [Linux runbook](docs/linux-runbook.md) | Reproduce the fixture and qualify the endpoint, moving image and shutdown |

This repository contains development source. See the [component licensing notes](docs/architecture.md) before distributing builds.
