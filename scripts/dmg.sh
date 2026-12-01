#!/bin/bash
# Builds build/Unhinged.dmg: a disk image whose window shows the app and an
# Applications shortcut on the engraved background.
#
# The background is Resources/DMGBackground.tiff (rebuild: branding/dmg/background.sh).
# Laying out the window drives Finder with AppleScript, so macOS may ask once
# whether this terminal may control Finder.
set -euo pipefail
cd "$(dirname "$0")/.."

VOLUME="Unhinged"
APP_NAME="Unhinged.app"
OUT="${OUT:-build/Unhinged.dmg}"
# Window content is 660 x 440 points; these are icon centres within it. They match
# branding/dmg/background.py, which keeps everything in the top 400 points.
APP_AT="170, 270"
APPS_AT="490, 270"

[ -d build/Unhinged.app ] || ./scripts/bundle.sh

WORK="$(mktemp -d)"
MOUNT=""
cleanup() {
  [ -n "$MOUNT" ] && hdiutil detach "$MOUNT" -quiet -force 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# Stage the contents.
STAGE="$WORK/stage"
mkdir -p "$STAGE/.background"
cp -R build/Unhinged.app "$STAGE/$APP_NAME"
ln -s /Applications "$STAGE/Applications"
cp Resources/DMGBackground.tiff "$STAGE/.background/background.tiff"

# A read-write image first, so Finder can save the window layout into it.
if [ -d "/Volumes/$VOLUME" ]; then hdiutil detach "/Volumes/$VOLUME" -quiet -force || true; fi
hdiutil create -quiet -srcfolder "$STAGE" -volname "$VOLUME" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg"
MOUNT="$(hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen | awk -F'\t' '/\/Volumes\//{print $NF}' | tail -1)"

# On a CI runner Finder may not answer; the image still works, just without the layout.
osascript <<APPLESCRIPT || echo "warning: couldn't lay out the window; the disk image keeps Finder's default view" >&2
tell application "Finder"
  tell disk "$VOLUME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 588}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "$APP_NAME" of container window to {$APP_AT}
    set position of item "Applications" of container window to {$APPS_AT}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT

# The disk's own icon (branding/dmg/volume-icon): the file alone isn't enough, the volume
# also needs its "has a custom icon" flag, set here on the writable image before it's
# compressed. It goes in after Finder has laid out the window: Finder rewrites the volume's
# root folder info when it saves the layout, which clears the flag. SetFile comes with the
# Xcode command line tools.
if [ -f Resources/VolumeIcon.icns ] && command -v SetFile >/dev/null 2>&1; then
  # Cosmetic: a failure here must not fail the build.
  { cp Resources/VolumeIcon.icns "$MOUNT/.VolumeIcon.icns" &&
    SetFile -c icnC "$MOUNT/.VolumeIcon.icns" &&
    SetFile -a V "$MOUNT/.VolumeIcon.icns" &&
    SetFile -a C "$MOUNT"; } || echo "warning: couldn't set the disk icon; the image keeps the stock one" >&2
else
  echo "warning: no custom disk icon (Resources/VolumeIcon.icns or SetFile missing)" >&2
fi

sync
hdiutil detach "$MOUNT" -quiet
MOUNT=""

# Compress into the final, read-only image.
rm -f "$OUT"
mkdir -p "$(dirname "$OUT")"
hdiutil convert "$WORK/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$OUT"
if [ -n "${SIGNING_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$OUT"
fi
echo "Built $OUT ($(du -h "$OUT" | cut -f1))"
