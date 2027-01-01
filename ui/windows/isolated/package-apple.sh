#!/bin/bash
# Stage the Qt app's own executable in a separate signed App Sandbox bundle.
set -eu
app=${1:?expected path to launcher.app}
signer=${2:?expected signing identity}
# The Rust backend is a separate executable. It does not inherit Qt's
# runpaths when started by the launcher (e.g. Brotli via FreeType).
backend="$app/Contents/MacOS/tsuki"
frameworks="$app/Contents/Frameworks"
test -x "$backend"
if ! otool -l "$backend" | awk '
    $1 == "cmd" { rpath = ($2 == "LC_RPATH") }
    rpath && $1 == "path" && $2 == "@executable_path/../Frameworks" { found = 1 }
    END { exit !found }
'; then
  install_name_tool -add_rpath '@executable_path/../Frameworks' "$backend"
  codesign --force --sign "$signer" --preserve-metadata=entitlements,flags "$backend"
fi
# sdl2-compat loads SDL3 dynamically by its unversioned library name.
if [[ -f "$frameworks/libSDL3.0.dylib" && ! -e "$frameworks/libSDL3.dylib" ]]; then
  ln -s libSDL3.0.dylib "$frameworks/libSDL3.dylib"
fi
bundle="$app/Contents/Helpers/Scene.app"
helper="$bundle/Contents/MacOS/tsuki-scene"
mkdir -p "$bundle/Contents/MacOS"
cp "$app/Contents/MacOS/tsuki-launcher" "$helper"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>tsuki-scene</string>
<key>CFBundleIdentifier</key><string>local.streaming.tsuki.scene</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
# Only the offscreen platform is needed inside this nested app.
src=$(cd "$(dirname "$0")/.."; pwd)
macdeployqt "$bundle" -qmldir="$src" -no-strip -codesign="$signer"
plugins="$bundle/Contents/PlugIns/platforms"
mkdir -p "$plugins"
platform="$plugins/libqoffscreen.dylib"
cp "$(qmake -query QT_INSTALL_PLUGINS)/platforms/libqoffscreen.dylib" "$platform"
for framework in QtCore QtGui; do
  old=$(otool -L "$platform" | awk -v f="/$framework.framework/" 'index($1,f) {print $1;exit}')
  test -n "$old"
  install_name_tool -change "$old" "@executable_path/../Frameworks/$framework.framework/Versions/A/$framework" "$platform"
done
codesign --force --sign "$signer" "$platform"
codesign --force --sign "$signer" --entitlements "$(dirname "$0")/scene.entitlements" "$bundle"
codesign --verify --strict --deep "$bundle"
