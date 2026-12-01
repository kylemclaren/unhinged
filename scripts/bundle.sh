#!/bin/bash
# Builds Unhinged.app (a menu bar app with no Dock icon) into ./build.
#
# Environment (all optional; the release workflow sets them):
#   VERSION                the marketing version, e.g. 0.2.0 (default 0.1.0)
#   BUILD_NUMBER           CFBundleVersion (default 1)
#   SIGNING_IDENTITY       a "Developer ID Application: …" identity. Without one the app is
#                          signed ad hoc, which runs here but which Gatekeeper refuses elsewhere.
#   UNIVERSAL=1            build for Apple silicon and Intel in one binary
#   SPARKLE_FEED_URL       appcast URL (default: GitHub latest release appcast.xml)
#   SPARKLE_PUBLIC_ED_KEY  base64 EdDSA public key for Sparkle signature verification
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-https://github.com/kylemclaren/unhinged/releases/latest/download/appcast.xml}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
ARCHS=()
[ "${UNIVERSAL:-0}" = 1 ] && ARCHS=(--arch arm64 --arch x86_64)

swift build -c release "${ARCHS[@]+"${ARCHS[@]}"}"
BIN="$(swift build -c release "${ARCHS[@]+"${ARCHS[@]}"}" --show-bin-path)/Unhinged"
APP=build/Unhinged.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Unhinged"

# Embed Sparkle.framework (universal arm64 + x86_64 from the XCFramework).
SPARKLE_FW="$(dirname "$BIN")/Sparkle.framework"
if [ ! -d "$SPARKLE_FW" ]; then
  SPARKLE_FW=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
fi
if [ ! -d "$SPARKLE_FW" ]; then
  echo "error: Sparkle.framework not found after swift build" >&2
  exit 1
fi
ditto "$SPARKLE_FW" "$APP/Contents/Frameworks/Sparkle.framework"
# The app icon, twice over:
#   Assets.car    the layered icon (Resources/AppIcon.icon) that macOS 26 draws crisply,
#                 with its own dark appearance. Compiled here by Xcode's actool, which
#                 needs Xcode 26 running on macOS 26. Elsewhere (a macos-15 CI runner,
#                 where actool crashes) the copy compiled earlier, Resources/AppIcon.car,
#                 is used instead. After changing the icon, refresh that copy:
#                   cp build/Unhinged.app/Contents/Resources/Assets.car Resources/AppIcon.car
#   AppIcon.icns  the flat icon for older macOS. Rebuild it with branding/icon/icns.sh.
if ! { xcrun --find actool >/dev/null 2>&1 && xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" \
    --app-icon AppIcon --include-all-app-icons --platform macosx --target-device mac \
    --minimum-deployment-target 14.0 --enable-on-demand-resources NO --development-region en \
    --output-partial-info-plist "$(mktemp)" --errors --warnings >/dev/null 2>&1; }; then
  echo "actool couldn't compile the layered icon here: using Resources/AppIcon.car" >&2
  cp Resources/AppIcon.car "$APP/Contents/Resources/Assets.car"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The sandbox marks for the menu's top bar: Fly.io's balloon for Sprites, boat.dev's boat.
cp Resources/Providers/*.svg "$APP/Contents/Resources/"

SPARKLE_KEY_PLIST=""
if [ -n "$SPARKLE_PUBLIC_ED_KEY" ]; then
  SPARKLE_KEY_PLIST="  <key>SUPublicEDKey</key><string>${SPARKLE_PUBLIC_ED_KEY}</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>dev.unhinged.app</string>
  <key>CFBundleName</key><string>Unhinged</string>
  <key>CFBundleDisplayName</key><string>Unhinged</string>
  <key>CFBundleExecutable</key><string>Unhinged</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Prototype</string>
  <key>SUFeedURL</key><string>${SPARKLE_FEED_URL}</string>
${SPARKLE_KEY_PLIST}
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUScheduledCheckInterval</key><integer>86400</integer>
  <key>SUAllowsAutomaticUpdates</key><true/>
</dict>
</plist>
PLIST

if [ -n "${SIGNING_IDENTITY:-}" ]; then
  # Developer ID: sign Sparkle's nested binaries inside-out first, then the app bundle.
  # Never use --deep with Sparkle (it breaks XPC entitlements/signatures).
  SFW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SFW/XPCServices/Installer.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SFW/XPCServices/Downloader.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SFW/Autoupdate"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SFW/Updater.app"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP/Contents/Frameworks/Sparkle.framework"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP ($VERSION, build $BUILD_NUMBER)"
