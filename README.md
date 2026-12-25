# Tsuki

Tsuki is a game streaming client for desktops and handhelds. Its minimal Qt Quick launcher connects to a Rust backend for pairing, playback, and input.

[Downloads](https://github.com/Nonary/Tsuki/releases) · [Release guide](docs/releases.md) · [Launcher guide](ui/windows/README.md) · [Screenshots](docs/ui-captures/README.md) · [Linux build guide](docs/linux-runbook.md) · [Windows dependencies](docs/windows-media.md)

![Tsuki game library](docs/ui-captures/tsuki/library.png)

Run `moonlight-7 modules list` to see independently updatable components. The [SDK module guide](https://github.com/Nonary/Streaming-SDK/tree/main/modules) covers signing, rollback and building the modular Linux client with `sdk/modules/distribution.py`.

## Get the source

```sh
git clone --recurse-submodules https://github.com/Nonary/Tsuki.git
cd Tsuki
```

After pulling changes in an existing checkout, run `git submodule update --init --recursive` to load the [Streaming SDK](https://github.com/Nonary/Streaming-SDK) revision pinned by this repository.

The client uses the Rust crate, C provider headers and Qt Quick module in `sdk/client`. Include that directory when staging sources for an offline build.

## Build and run locally

Start with the [native dependencies and pinned checkouts](docs/linux-runbook.md#local-build-and-offline-checks). The commands below assume the Cargo dependencies are already cached. Tsuki keeps the Moonlight 7 executable names and profile paths for compatibility.

```sh
cargo build --workspace --locked --offline
target/debug/moonlight-7 --help
target/debug/moonlight-7 fixture
```

Use [Settings → Plugins](docs/plugins.md) to discover, install and manage signed extensions. Normal streaming needs no repository plugins. [Core providers](docs/core-plugins.md) let developers replace the streaming protocol, launcher, decoder, renderer, filters, pacing, input mapping, gamepads and audio output. [Try a replacement UI and native filter](examples/providers/README.md) using the same backend-owned settings pages.

See [command-line entry points](docs/cli.md) for assisted Windows commands and catalog output.

| Project record | What it answers |
| --- | --- |
| [Architecture](docs/architecture.md) | Which parts of Vibeshine 3.0 carry over, who owns them and where the behavior is documented |
| [Built-in PyroWave compatibility](client/streaming/README.md) | Host offers, supported profiles and packet handling |
| [Client fork feature catalog](docs/client-forks.md) | Original 76 cases and their SDK or engine requirements |
| [Streaming protocols](docs/stream-providers.md) | Host and session providers, stream I/O and a standalone C example |
| [Client SDK extensions](docs/sdk-extensions.md) | Provider-defined streams, package API examples and the 38-case implementation map |
| [Decision 0001](docs/decisions/0001-session-and-hooks.md) | Why the session owner and per-operation hooks have different powers |
| [Linux runbook](docs/linux-runbook.md) | Reproduce the fixture and qualify the endpoint, moving image and shutdown |

This repository contains development source. See the [component licensing notes](docs/architecture.md) before distributing builds.
