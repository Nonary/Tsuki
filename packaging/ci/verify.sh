#!/usr/bin/env bash
set -euo pipefail
cd dist
expected=(
    "Tsuki-Linux-x64-$VERSION.AppImage"
    "Tsuki-Linux-x64-$VERSION.flatpak"
    "Tsuki-Windows-x64-$VERSION-portable.zip"
    "Tsuki-Windows-x64-$VERSION-setup.exe"
    "Tsuki-macOS-arm64-$VERSION.dmg"
    "Tsuki-macOS-x64-$VERSION.dmg"
)
diff -u <(printf '%s\n' "${expected[@]}" | LC_ALL=C sort) <(find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort)
for file in "${expected[@]}"; do
    [[ -s $file && -f $file && ! -L $file ]]
done
sha256sum "${expected[@]}" > SHA256SUMS
sha256sum --check SHA256SUMS
