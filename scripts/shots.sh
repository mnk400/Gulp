#!/bin/bash
# Retakes Gulp's screenshots and its demo video, with made-up history.
#
#   scripts/shots.sh [output folder]     default: build/shots
#
# Hands off for about a minute: it needs the screen, and a real download runs.
# Your own Gulp's history and settings aren't touched, but quit it first.
set -euo pipefail
cd "$(dirname "$0")/.."

out=${1:-build/shots}
mkdir -p "$out"
out=$(cd "$out" && pwd)

for tool in gallery-dl ffmpeg cwebp; do
    command -v "$tool" >/dev/null || { echo "Needs $tool: brew install gallery-dl ffmpeg webp"; exit 1; }
done
if pgrep -xq Gulp; then echo "Quit Gulp first."; exit 1; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Building…"
# Its own bundle id, so it shares no settings with the Gulp you use.
xcodebuild -project Gulp.xcodeproj -scheme Gulp -configuration Release -derivedDataPath build/shots-build \
    PRODUCT_BUNDLE_IDENTIFIER=cc.manik.Gulp.shots CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    -quiet build
swiftc -O scripts/shots/main.swift -o "$work/shots"

# A home folder for Gulp: only this many files, at a pace you can follow.
data="$work/home/Library/Application Support/GalleryDL"
mkdir -p "$data" "$work/home/Downloads" "$work/raw"
echo '{"extractor":{"image-range":"1-18","sleep":0.15},"downloader":{"rate":"8M"}}' > "$data/config.json"

echo "Taking pictures. Leave the mouse and keyboard alone…"
"$work/shots" build/shots-build/Build/Products/Release/Gulp.app scripts/shots/backdrop.webp "$work/home" "$work/raw"

# The video's first frame stands in for it until it plays.
mov="$work/raw/download.mov"
ffmpeg -v error -y -i "$mov" -frames:v 1 "$work/window.png"
cwebp -quiet -q 88 -sharp_yuv "$work/window.png" -o "$out/window.webp"

for png in "$work"/raw/*.png; do
    # From the display's colours to the web's.
    sips --matchTo '/System/Library/ColorSync/Profiles/sRGB Profile.icc' "$png" >/dev/null
    cwebp -quiet -q 88 -sharp_yuv "$png" -o "$out/$(basename "$png" .png).webp"
done

# The end fades into the first frame, so the loop has no jump.
length=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$mov")
ffmpeg -v error -y -i "$mov" -an -filter_complex "
    [0:v]fps=30,settb=1/30,split[whole][start];
    [start]trim=end_frame=1,loop=loop=18:size=1,setpts=N,settb=1/30[first];
    [whole][first]xfade=transition=fade:duration=0.4:offset=$(echo "$length - 0.5" | bc)" \
    -c:v libx264 -preset slow -crf 21 -pix_fmt yuv420p \
    -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart "$out/download.mp4"

echo "Done: $out"
ls -lh "$out" | awk 'NR > 1 { print "  " $9, $5 }'
