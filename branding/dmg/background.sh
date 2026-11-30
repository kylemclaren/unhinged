#!/bin/bash
# Renders the DMG window background at 1x and 2x and packs both into one TIFF,
# which Finder picks from according to the display. Writes:
#   background.png, background@2x.png   (here, for looking at)
#   ../../Resources/DMGBackground.tiff  (what scripts/dmg.sh puts in the disk image)
set -euo pipefail
cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 background.py >/dev/null
printf '<!doctype html><style>html,body{margin:0}img{display:block}</style><img src="file://%s/background.svg" width="660" height="440">' "$PWD" > "$WORK/bg.html"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
  --user-data-dir="$WORK/profile" --allow-file-access-from-files \
  --window-size=660,440 --screenshot="$WORK/bg@2x.png" "file://$WORK/bg.html" >/dev/null 2>&1

magick "$WORK/bg@2x.png" -strip -units PixelsPerInch -density 144 "background@2x.png"
magick "$WORK/bg@2x.png" -filter Lanczos -resize 660x440 -strip -units PixelsPerInch -density 72 "background.png"
mkdir -p ../../Resources
tiffutil -cathidpicheck background.png background@2x.png -out ../../Resources/DMGBackground.tiff >/dev/null
echo "Built Resources/DMGBackground.tiff"
