#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"
scratch=$(mktemp -d)
trap 'rm -f "$scratch/clock.o" "$scratch/replay"; rmdir "$scratch"' EXIT
cc -std=c11 -O2 -Wall -Wextra -Werror -c sdk/runtime/native/tests/fifo_replay.c -o "$scratch/clock.o"
rustc --edition 2024 -O -C link-arg="$scratch/clock.o" scripts/replay-stalls.rs -o "$scratch/replay"
"$scratch/replay" "$@"
