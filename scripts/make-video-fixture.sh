#!/usr/bin/env bash
# Make independent synthetic video, with one length-prefixed Annex B unit per record.
set -euo pipefail
if [[ $# != 1 && ! ( $# == 2 && ( "${2:-}" == --short-gop || "${2:-}" == --demo || "${2:-}" == --sweep ) ) ]]; then
    echo 'Usage: make-video-fixture.sh OUTPUT [--short-gop | --demo | --sweep]' >&2
    exit 2
fi
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
gop=()
source=testsrc2=size=1280x720:rate=60
if [[ ${2:-} == --demo ]]; then
    source="smptehdbars=size=3840x2160:rate=60[bg];color=white:size=64x240:rate=60[mark];[bg][mark]overlay=x=3820*t:y=1400"
elif [[ ${2:-} == --sweep ]]; then
    source="smptehdbars=size=1280x720:rate=120[bg];color=white:size=32x120:rate=120[mark];[bg][mark]overlay=x=2500*t:y=480"
elif [[ ${2:-} == --short-gop ]]; then
    gop=(-g 20 -keyint_min 20 -sc_threshold 0)
fi
ffmpeg -hide_banner -loglevel error -f lavfi -i "$source" \
    -frames:v 60 -an -c:v libx264 -threads 2 -pix_fmt yuv420p -colorspace bt709 \
    -preset ultrafast -tune zerolatency "${gop[@]}" -f h264 "$scratch/clip.h264"
ffprobe -v error -show_entries packet=size,pos -of json "$scratch/clip.h264" > "$scratch/packets.json"
python3 - "$scratch" "$1" <<'PY'
import json
from pathlib import Path
import sys

scratch, target = map(Path, sys.argv[1:])
packets = json.loads((scratch / "packets.json").read_text())["packets"]
with (scratch / "clip.h264").open("rb") as clip, target.open("xb") as out:
    for packet in packets:
        size = int(packet["size"])
        clip.seek(int(packet["pos"]))
        data = clip.read(size)
        if len(data) != size or not 0 < size <= 1024 * 1024:
            raise ValueError("invalid fixture packet")
        out.write(size.to_bytes(4, "big"))
        out.write(data)
PY
