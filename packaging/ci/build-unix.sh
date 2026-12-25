#!/usr/bin/env bash
# Run from the source root, in the target SDK. Build each package in a clean checkout.
set -euo pipefail
root=$PWD
export MOONLIGHT_COMMON_CHECKOUT="$root/deps/common" MOONLIGHT_QT="$root/deps/qt"
export MOONLIGHT7_UPDATE_REPO=Nonary/Tsuki
jobs=${JOBS:-4}
qmake=${QMAKE:-qmake}
mkdir -p build/ui
cmake -S deps/mdns -B build/mdns -G Ninja -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$root/build/prefix"
cmake --build build/mdns -j "$jobs"
cmake --install build/mdns
(
    cd build/ui
    set -- MDNS_PREFIX="$root/build/prefix" VERSION="$VERSION"
    if [[ $(uname) == Darwin ]]; then
        set -- "$@" "QMAKE_APPLE_DEVICE_ARCHS=$(uname -m)" "QMAKE_MACOSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET"
        # Xcode's Clang requires the ARM intrinsic declaration before Qt's qyieldcpu.h.
        if [[ $(uname -m) == arm64 ]]; then
            set -- "$@" "QMAKE_CXXFLAGS+=-include arm_acle.h"
        fi
    fi
    "$qmake" ../../ui/windows/ui.pro "$@"
    make -s -j "$jobs"
)
if [[ $(uname) == Darwin ]]; then
    bin=build/ui/Moonlight7.app/Contents/MacOS
    mkdir -p "$bin/../Frameworks"
    cp deps/mac/lib/lib{SDL2,SDL3,avcodec.62,avutil.60,swscale.9,ssl.3,crypto.3,opus.0}.dylib "$bin/../Frameworks/"
else
    bin=build/stage/bin
    mkdir -p "$bin" build/pyro
    cp build/ui/Moonlight7 "$bin/"
    cp -R build/ui/core-plugins "$bin/"
    for name in core-vrr core-repair; do
        cmake -S "sdk/modules/client/$name" -B "build/$name" -G Ninja -DCMAKE_BUILD_TYPE=Release
        cmake --build "build/$name" -j "$jobs"
        cmake --install "build/$name" --prefix "$root/$bin"
    done
    ctest --test-dir build/core-repair -R '^cadence$' --output-on-failure
    (
        cd build/pyro
        "$qmake" ../../sdk/modules/client/pyro/linux.pro MOONLIGHT_QT="$MOONLIGHT_QT" PYRO_DECK_SHADERS=1
        make -s -j "$jobs" libm7pyro.a
    )
    export M7_PYRO_LIB_DIR="$root/build/pyro"
fi
cargo build --locked --offline --release -j "$jobs" --bin moonlight-7
install -m755 target/release/moonlight-7 "$bin/"
if [[ $(uname) == Darwin ]]; then
    python3 packaging/ci/notices.py "$bin/../Resources/licenses"
else
    python3 packaging/ci/notices.py "$bin/licenses"
fi
bash packaging/ci/smoke.sh "$bin"
