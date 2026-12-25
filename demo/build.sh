#!/bin/bash
# Ricrea StreetCut-Demo.mp4. Interfaccia e dati sono simulati.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
clang -O2 -fobjc-arc film.m -framework Cocoa -framework CoreImage -o "$work/film"
(cd "$work" && python3 "$OLDPWD/music.py")
"$work/film" | ffmpeg -v error -y -f rawvideo -pix_fmt rgb0 -s 1280x720 -r 25 -i - \
    -f s16le -ar 32000 -ac 1 -i "$work/track.raw" \
    -vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" \
    -c:v libx264 -preset slow -crf 18 -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -af "pan=stereo|c0=0.708*c0|c1=0.708*c0" -c:a aac -b:a 192k -ar 48000 -t 42 -movflags +faststart "${1:-../StreetCut-Demo.mp4}"
