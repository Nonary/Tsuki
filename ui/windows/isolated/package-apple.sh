#!/bin/bash
# Stage the Qt app's own executable in a separate signed App Sandbox bundle.
set -eu
app=${1:?expected path to launcher.app}
signer=${2:?expected signing identity}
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
