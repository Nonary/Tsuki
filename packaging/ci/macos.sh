#!/usr/bin/env bash
set -euo pipefail
case "$(uname -m)" in
    arm64) arch=arm64 ;;
    x86_64) arch=x64 ;;
    *) exit 1 ;;
esac
# Both runners use the same universal media libraries as the pinned Qt client.
# These dylibs target macOS 13 and are already relocatable inside Contents/Frameworks.
curl -fsSL --retry 3 https://github.com/moonlight-stream/moonlight-qt-deps/releases/download/v8/macOS-universal.zip -o deps/mac.zip
echo 'a671b212d7fa7b73eaa7be2b8f50e69009f2a6c9fcc14439910682a6e56a6501  deps/mac.zip' | shasum -a 256 -c -
unzip -q deps/mac.zip -d deps/mac
prefix=$PWD/deps/mac
export OPENSSL_DIR="$prefix" OPENSSL_ROOT_DIR="$prefix" MACOSX_DEPLOYMENT_TARGET=13.0
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
export RUSTFLAGS="-C link-arg=-Wl,-rpath,@executable_path/../Frameworks"
# nanors selects SIMD implementations at runtime. Let Apple's Clang link
# the compiler-rt CPU detection helpers referenced by its x86_64 object.
if [[ $arch == x64 ]]; then
    RUSTFLAGS+=" -C default-linker-libraries=yes"
fi
mkdir -p "$PKG_CONFIG_PATH"
for lib in avcodec.62 avutil.60 swscale.9 ssl.3 crypto.3 opus.0; do
    ln -s "lib$lib.dylib" "$prefix/lib/lib${lib%.*}.dylib"
done
# The dependency archive contains headers and libraries without .pc files.
pc() {
    cat > "$PKG_CONFIG_PATH/$1.pc" <<PC
Name: $1
Description: Moonlight macOS $1
Version: $2
Cflags: -I$prefix/include -I$prefix/include/SDL2
Libs: -L$prefix/lib $3
PC
}
pc sdl2 2.32.70 -lSDL2
pc sdl3 3.4.12 -lSDL3
pc libavcodec 62.28.101 -lavcodec
pc libavutil 60.26.101 -lavutil
pc libswscale 9.5.101 -lswscale
pc openssl 3.6.3 '-lssl -lcrypto'
pc opus 1 -lopus
bash packaging/ci/build-unix.sh
mkdir -p build/dmg dist
app="$PWD/build/dmg/Tsuki.app"
mv build/ui/Moonlight7.app "$app"
bin="$app/Contents/MacOS"
# Non-code resources belong in Resources for codesign. Both entry points
# resolve the launcher binding alongside their executables.
mv "$bin/core-plugins" "$app/Contents/Resources/"
ln -s ../Resources/core-plugins "$bin/core-plugins"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string io.github.Nonary.Tsuki "$plist"
plutil -replace CFBundleDisplayName -string Tsuki "$plist"
plutil -replace CFBundleName -string Tsuki "$plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$plist"
plutil -replace CFBundleVersion -string "$VERSION" "$plist"
plutil -replace NSLocalNetworkUsageDescription -string 'Discover and connect to your streaming PC.' "$plist"
plutil -replace NSBonjourServices -json '["_nvstream._tcp"]' "$plist"
# Qt Quick pulls in QtSql. Keep SQLite, but omit optional database drivers
# that link to PostgreSQL, Mimer and ODBC installations on Qt's build host.
(
    drivers="$(qmake -query QT_INSTALL_PLUGINS)/sqldrivers"
    mkdir -p build/unused-drivers
    trap 'for f in build/unused-drivers/*.dylib; do mv "$f" "$drivers/"; done' EXIT
    shopt -s nullglob
    for driver in "$drivers"/*.dylib; do
        [[ "$driver" == */libqsqlite.dylib ]] || mv "$driver" build/unused-drivers/
    done
    macdeployqt "$app" -qmldir="$PWD/ui/windows" -executable="$bin/moonlight-7"
)
# Keep the native Cocoa backend for users. Hosted Intel runners can block
# on a desktop dialog, so package the same offscreen backend used pre-deploy.
platforms="$app/Contents/PlugIns/platforms"
test -f "$platforms/libqcocoa.dylib"
cp "$(qmake -query QT_INSTALL_PLUGINS)/platforms/libqoffscreen.dylib" "$platforms/"
# Fail if either entry point or a shipped library still resolves to the build host.
find "$app" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -111 \) -print0 |
while IFS= read -r -d '' item; do
    if file -b "$item" | grep -q 'Mach-O'; then
        if otool -L "$item" | grep -E '^[[:space:]]+/(opt/|usr/local/|Users/|private/|Applications/)'; then
            echo "Unbundled dependency in $item" >&2
            exit 1
        fi
    fi
done
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
for key in CFBundleShortVersionString CFBundleVersion; do
    [[ $(plutil -extract "$key" raw -o - "$plist") == "$VERSION" ]]
done
for exe in Moonlight7 moonlight-7; do
    lipo "$bin/$exe" -verify_arch "$(uname -m)"
done
unset QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
QT_QPA_PLATFORM=offscreen bash packaging/ci/smoke.sh "$bin"
ln -s /Applications build/dmg/Applications
image="dist/Tsuki-macOS-$arch-$VERSION.dmg"
hdiutil create -volname Tsuki -srcfolder build/dmg -format UDZO "$image"
hdiutil verify "$image"
