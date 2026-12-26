# Tsuki

Tsuki is a game streaming client for desktops and handhelds. Its minimal Qt Quick launcher connects to a Rust backend for pairing, playback, and input.

[Launcher guide](ui/windows/README.md) · [Screenshots](docs/ui-captures/README.md) · [Linux build guide](docs/linux-runbook.md) · [Windows dependencies](docs/windows-media.md)

![Tsuki game library](docs/ui-captures/tsuki/library.png)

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
| [Roadmap](docs/roadmap.md) | Next work, dependencies, acceptance evidence and deferred features |
| [Linux runbook](docs/linux-runbook.md) | Reproduce the fixture and qualify the endpoint, moving image and shutdown |

This repository contains development source. See the [component licensing notes](docs/architecture.md) before distributing builds.
