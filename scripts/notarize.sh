#!/bin/bash
# Notarises a signed disk image with Apple and staples the ticket to it, so Gatekeeper
# opens the app without asking, even offline.
#
# Usage: scripts/notarize.sh build/Unhinged-0.2.0.dmg
# Needs NOTARY_APPLE_ID, NOTARY_PASSWORD (an app-specific password) and NOTARY_TEAM_ID.
set -euo pipefail
DMG="$1"
: "${NOTARY_APPLE_ID:?}" "${NOTARY_PASSWORD:?}" "${NOTARY_TEAM_ID:?}"

xcrun notarytool submit "$DMG" \
  --apple-id "$NOTARY_APPLE_ID" --password "$NOTARY_PASSWORD" --team-id "$NOTARY_TEAM_ID" \
  --wait --timeout 30m
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
echo "Notarised $DMG"
