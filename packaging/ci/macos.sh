#!/usr/bin/env bash
set -euo pipefail
case "$(uname -m)" in
    arm64) arch=arm64 ;;
    x86_64) arch=x64 ;;
    *) exit 1 ;;
esac
export OPENSSL_DIR="$(brew --prefix openssl@3)"
export PKG_CONFIG_PATH="$OPENSSL_DIR/lib/pkgconfig:$(brew --prefix)/lib/pkgconfig"
export CMAKE_PREFIX_PATH="$OPENSSL_DIR:${CMAKE_PREFIX_PATH:-}"
export MACOSX_DEPLOYMENT_TARGET="$(sw_vers -productVersion | cut -d. -f1).0"
bash packaging/ci/build-unix.sh
mkdir -p build/dmg dist
app="$PWD/build/dmg/Tsuki.app"
mv build/ui/Moonlight7.app "$app"
bin="$app/Contents/MacOS"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string io.github.Nonary.Tsuki "$plist"
plutil -replace CFBundleDisplayName -string Tsuki "$plist"
plutil -replace NSLocalNetworkUsageDescription -string 'Discover and connect to your streaming PC.' "$plist"
plutil -replace NSBonjourServices -json '["_nvstream._tcp"]' "$plist"
macdeployqt "$app" -qmldir="$PWD/ui/windows" -executable="$bin/moonlight-7" -no-codesign
# Fail if either entry point or a shipped library still resolves to the build host.
find "$app" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -111 \) -print0 |
while IFS= read -r -d '' item; do
    if file -b "$item" | grep -q 'Mach-O'; then
        if otool -L "$item" | grep -E '^[[:space:]]+/(opt/|usr/local/|Users/|private/)'; then
            echo "Unbundled dependency in $item" >&2
            exit 1
        fi
    fi
done
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
unset QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
bash packaging/ci/smoke.sh "$bin"
ln -s /Applications build/dmg/Applications
image="dist/Tsuki-macOS-$arch-$VERSION.dmg"
hdiutil create -volname Tsuki -srcfolder build/dmg -format UDZO "$image"
hdiutil verify "$image"
