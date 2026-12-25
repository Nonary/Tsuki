#!/usr/bin/env bash
set -euo pipefail
export MOONLIGHT_COMMON_CHECKOUT="$PWD/deps/common" M7_PYRO_LIB_DIR="$PWD/build/pyro"
cargo test --release --workspace --locked --offline -- --test-threads=1
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
mkdir -p build/updates
(cd build/updates && qmake ../../ui/windows/tests/integrations.pro && make -s -j4 && ./integrations && FLATPAK_ID=io.github.Nonary.Sooki ./integrations)
"$(qmake -query QT_INSTALL_BINS)/qmltestrunner" -import sdk/client/qml -input ui/windows/tests/tst_launcher_pages.qml
