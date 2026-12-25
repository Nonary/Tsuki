#!/usr/bin/env bash
set -euo pipefail
# Retain the existing Deck identity so upgrades keep preferences and pairing.
app=io.github.Nonary.Sooki
branch=6.11
rust=$(rustc --print sysroot)
mkdir -p build/cargo dist
# Use only downloaded crates in the SDK. No host Cargo config or credentials.
cp -a --reflink=auto "${CARGO_HOME:-$HOME/.cargo}/registry" build/cargo/
flatpak run --command=bash --devel --unshare=network --filesystem="$PWD" \
    --filesystem="$rust:ro" --env=PATH="$rust/bin:/app/bin:/usr/bin" \
    --env=CARGO_HOME="$PWD/build/cargo" --env=ROOT="$PWD" --env=VERSION="$VERSION" \
    --env=JOBS="${JOBS:-4}" "org.kde.Sdk//$branch" -ec 'cd "$ROOT"; bash packaging/ci/build-unix.sh'
flatpak build-init --arch=x86_64 build/app "$app" org.kde.Sdk org.kde.Platform "$branch"
cp -a build/stage/bin build/app/files/
install -Dm644 ui/windows/assets/tsuki.svg "build/app/files/share/icons/hicolor/scalable/apps/$app.svg"
install -Dm644 packaging/ci/Tsuki.desktop "build/app/files/share/applications/$app.desktop"
flatpak build-finish --command=Moonlight7 --share=ipc --share=network --socket=pulseaudio \
    --socket=wayland --socket=x11 --device=dri --device=input --filesystem=/run/udev:ro \
    --env=SOOKI_CORE_SLOTS=1 --env=SOOKI_TIMED_FIFO=1 --env=SOOKI_PYRO_ASYNC_COMPUTE=1 build/app
flatpak build-export build/repo build/app master
bundle="dist/Tsuki-Linux-x64-$VERSION.flatpak"
flatpak build-bundle --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo build/repo "$bundle" "$app" master
ostree --repo=build/verify init --mode=archive
flatpak build-import-bundle build/verify "$bundle"
ref="app/$app/x86_64/master"
test "$(ostree --repo=build/repo rev-parse "$ref")" = "$(ostree --repo=build/verify rev-parse "$ref")"
ostree --repo=build/verify fsck
ostree --repo=build/verify checkout --user-mode "$ref" build/unpacked
flatpak run --command=bash --unshare=network --filesystem="$PWD:ro" \
    "org.kde.Platform//$branch" "$PWD/packaging/ci/smoke.sh" "$PWD/build/unpacked/files/bin"
