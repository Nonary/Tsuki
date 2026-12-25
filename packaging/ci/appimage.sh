#!/usr/bin/env bash
# Package a clean build-unix.sh stage. No FUSE mount or root privileges required.
set -euo pipefail
mkdir -p dist build/tools
tools=$PWD/build/tools
fetch() {
    local file=$tools/${1##*/}
    if [[ ! -f $file ]]; then
        curl --fail --silent --show-error --location --retry 3 "https://github.com/$1" -o "$file"
    fi
    echo "$2  $file" | sha256sum --check
}
fetch linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-x86_64.AppImage \
    c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d
fetch linuxdeploy/linuxdeploy-plugin-qt/releases/download/1-alpha-20250213-1/linuxdeploy-plugin-qt-x86_64.AppImage \
    15106be885c1c48a021198e7e1e9a48ce9d02a86dd0a1848f00bdbf3c1c92724
fetch AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
    2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
chmod +x "$tools"/*.AppImage
export APPIMAGE_EXTRACT_AND_RUN=1 NO_STRIP=1 PATH="$tools:$PATH"
export QMAKE="${QMAKE:-qmake}" QML_SOURCES_PATHS="$PWD/ui/windows"
plugins=$("$QMAKE" -query QT_INSTALL_PLUGINS)
if [[ -f $plugins/platforms/libqwayland.so ]]; then
    export EXTRA_PLATFORM_PLUGINS='libqoffscreen.so;libqwayland.so'
else
    export EXTRA_PLATFORM_PLUGINS='libqoffscreen.so;libqwayland-egl.so;libqwayland-generic.so'
fi
app=build/AppDir
mkdir -p "$app/usr"
cp -a build/stage/bin "$app/usr/"
install -Dm644 packaging/ci/Tsuki.desktop "$app/usr/share/applications/Tsuki.desktop"
install -Dm644 ui/windows/assets/tsuki.svg "$app/usr/share/icons/hicolor/scalable/apps/io.github.Nonary.Sooki.svg"
linuxdeploy-x86_64.AppImage --appdir "$app" --plugin qt \
    --exclude-library='libwayland-*.so*' --exclude-library='libEGL*.so*' --exclude-library='libGLX_mesa.so*'
# Let the host compositor and graphics driver supply the matching window-system libraries.
find "$app/usr/lib" -maxdepth 1 \( -name 'libwayland-*.so*' -o -name 'libEGL*.so*' -o -name 'libGLX_mesa.so*' \) -delete
test -x "$app/AppRun"
test -f "$app/Tsuki.desktop"
test -f "$app/io.github.Nonary.Sooki.svg"
image="$PWD/dist/Tsuki-Linux-x64-$VERSION.AppImage"
mksquashfs "$app" build/image.squashfs -noappend -all-root -comp zstd -no-progress
cat "$tools/runtime-x86_64" build/image.squashfs > "$image"
chmod +x "$image"
mkdir build/extracted
(cd build/extracted && "$image" --appimage-extract >/dev/null)
unset QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH LD_LIBRARY_PATH
root=build/extracted/squashfs-root
bash packaging/ci/smoke.sh "$root/usr/bin"
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "$root/AppRun" --smoke-test
