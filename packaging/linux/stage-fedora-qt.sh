#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
  echo "Usage: $0 BUILD_STAGE_DIR" >&2
  exit 2
fi

stage=$(realpath -m -- "$1")
mkdir -p -- "$stage"
if [[ -e "$stage/qt" || -e "$stage/qt.conf" ]]; then
  echo "Qt runtime already exists in $stage" >&2
  exit 1
fi

qmake=${QMAKE:-qmake6}
command -v "$qmake" >/dev/null 2>&1 || {
  echo "Qt 6 qmake was not found; set QMAKE to its path" >&2
  exit 1
}
qt_libs=$("$qmake" -query QT_INSTALL_LIBS)
qt_plugins=$("$qmake" -query QT_INSTALL_PLUGINS)
qt_qml=$("$qmake" -query QT_INSTALL_QML)
license_root=${QT_LICENSE_DIR:-/usr/share/licenses}
for path in "$qt_libs" "$qt_plugins" "$qt_qml"; do
  [[ -d "$path" ]] || { echo "Qt runtime directory is missing: $path" >&2; exit 1; }
done

temporary=$(mktemp -d "$stage/.tsuki-qt.XXXXXXXX")
trap 'rm -rf -- "$temporary"' EXIT
mkdir -p "$temporary/qt/lib" "$temporary/qt/plugins" "$temporary/qt/qml" "$temporary/qt/licenses"
shopt -s nullglob
libraries=("$qt_libs"/libQt6*.so.6)
license_dirs=("$license_root"/qt6-*)
if ((${#libraries[@]} == 0)); then
  echo "No versioned Qt 6 shared libraries found in $qt_libs" >&2
  exit 1
fi
if ((${#license_dirs[@]} == 0)); then
  echo "Qt license files were not found under $license_root" >&2
  exit 1
fi
cp -L -- "${libraries[@]}" "$temporary/qt/lib/"
cp -aL -- "$qt_plugins/." "$temporary/qt/plugins/"
cp -aL -- "$qt_qml/." "$temporary/qt/qml/"
cp -aL -- "${license_dirs[@]}" "$temporary/qt/licenses/"

for required in \
  "$temporary/qt/plugins/platforms/libqwayland.so" \
  "$temporary/qt/plugins/imageformats/libqsvg.so" \
  "$temporary/qt/qml/QtQuick/Controls/Basic/qmldir"; do
  [[ -f "$required" ]] || { echo "Required Qt runtime file is missing: $required" >&2; exit 1; }
done
cat > "$temporary/qt.conf" <<'QTCONF'
[Paths]
Prefix=qt
Libraries=lib
Plugins=plugins
QmlImports=qml
QTCONF
mv -- "$temporary/qt" "$stage/qt"
mv -- "$temporary/qt.conf" "$stage/qt.conf"
echo "Staged Qt libraries, plugins, QML imports and license files in $stage"
