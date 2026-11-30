#!/bin/bash
# Builds Unhinged.icns, the app icon: the menu bar glyph in ink on the ivory tile.
#
# Each SVG is rendered once at 1024 px by headless Chrome (ImageMagick's own SVG
# renderer drops the grain and shadow filters), then scaled down:
#   opt-glyph.svg        -> 1024 down to 64
#   opt-glyph-small.svg  -> 32, 16   (a larger, heavier cut of the glyph)
set -euo pipefail
cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 angle.py >/dev/null

render() {  # render NAME.svg -> $WORK/NAME.png (1024 px, transparent background)
  printf '<!doctype html><style>html,body{margin:0;background:transparent}img{display:block}</style><img src="file://%s/%s.svg" width="1024" height="1024">' "$PWD" "$1" > "$WORK/$1.html"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --user-data-dir="$WORK/profile" --allow-file-access-from-files \
    --default-background-color=00000000 --window-size=1024,1024 \
    --screenshot="$WORK/$1.png" "file://$WORK/$1.html" >/dev/null 2>&1
}
for name in opt-glyph opt-glyph-small; do render "$name"; done

SET="$WORK/Unhinged.iconset"
mkdir -p "$SET"
scale() {  # scale SOURCE SIZE FILE
  magick "$WORK/$1.png" -filter Lanczos -resize "$2x$2" -strip "PNG32:$SET/$3"
}
scale opt-glyph       1024 icon_512x512@2x.png
scale opt-glyph        512 icon_512x512.png
scale opt-glyph        512 icon_256x256@2x.png
scale opt-glyph        256 icon_256x256.png
scale opt-glyph        256 icon_128x128@2x.png
scale opt-glyph        128 icon_128x128.png
scale opt-glyph         64 icon_32x32@2x.png
scale opt-glyph-small   32 icon_32x32.png
scale opt-glyph-small   32 icon_16x16@2x.png
scale opt-glyph-small   16 icon_16x16.png

iconutil -c icns "$SET" -o Unhinged.icns
cp "$WORK/opt-glyph.png" Unhinged-1024.png
# The copy the app bundle is built with.
mkdir -p ../../Resources && cp Unhinged.icns ../../Resources/AppIcon.icns
echo "Built $PWD/Unhinged.icns"
