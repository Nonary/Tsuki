#!/usr/bin/env bash
set -euo pipefail
sudo apt-get update
sudo apt-get install -y ninja-build libsdl2-dev libopus-dev libavcodec-dev libavutil-dev \
    libswscale-dev libssl-dev libfreetype-dev libasound2-dev libgl-dev libwayland-dev \
    libwayland-bin libvulkan-dev glslang-tools glslc squashfs-tools libxcb-cursor0 libxkbcommon-x11-0 \
    libxtst-dev libxss-dev libxfixes-dev libxrandr-dev libxkbcommon-dev libxinerama-dev \
    libxcursor-dev libxi-dev libdrm-dev libgbm-dev libudev-dev libdecor-0-dev wayland-protocols
# Ubuntu 24.04 supplies SDL2 for the viewer. The launcher also needs SDL3.
curl -fsSL --retry 3 https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-3.4.22.tar.gz -o deps/SDL.tar.gz
echo '60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427  deps/SDL.tar.gz' | sha256sum -c -
tar xzf deps/SDL.tar.gz -C deps
cmake -S deps/SDL3-3.4.22 -B build/sdl -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_SHARED=ON
cmake --build build/sdl --parallel 4
sudo cmake --install build/sdl
sudo ldconfig
