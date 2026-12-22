#!/usr/bin/env bash
# Exercise common-c callback routing on SDL's virtual controller (no hardware).
set -euo pipefail
cd "$(dirname "$0")/.."
common=${MOONLIGHT_COMMON_CHECKOUT:-../moonlight-qt/moonlight-common-c/moonlight-common-c}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
git -C "$common" archive 94c65fd364d17b223f00a8763c9a5d94a66cb8dd src | tar -x -C "$out"
ds=client/native/dualsense
qt=$ds/qt/app/streaming/input
audio=(sdl2 opus)
flags=()
if [[ $(uname -s) == Linux ]] && pkg-config --exists alsa; then
    audio+=(alsa)
    flags+=(-DHAVE_DUALSENSE_ALSA)
fi
${CXX:-c++} "${flags[@]}" -std=c++17 -pthread -I"$out/src" -Iclient/streaming/include -Iclient/native -I"$ds" \
    $(pkg-config --cflags "${audio[@]}") \
    client/native/tests/dualsense_feedback.cpp "$ds/feedback.cpp" \
    "$qt/dualsensehid.cpp" "$qt/dualsensehaptics.cpp" \
    $(pkg-config --libs "${audio[@]}") -o "$out/feedback"
"$out/feedback"
