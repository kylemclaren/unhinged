#!/bin/bash
# Generates a Sparkle 2 appcast.xml for a release archive.
#
# Usage:
#   VERSION=0.2.0 BUILD_NUMBER=18 ZIP_PATH=dist/Unhinged-0.2.0.zip \
#   ED_SIGNATURE="..." DOWNLOAD_URL="https://github.com/kylemclaren/unhinged/releases/download/v0.2.0/Unhinged-0.2.0.zip" \
#   OUT=dist/appcast.xml ./scripts/appcast.sh
set -euo pipefail

: "${VERSION:?}" "${BUILD_NUMBER:?}" "${ZIP_PATH:?}" "${ED_SIGNATURE:?}" "${DOWNLOAD_URL:?}"
OUT="${OUT:-dist/appcast.xml}"
RELEASE_PAGE="${RELEASE_PAGE:-https://github.com/kylemclaren/unhinged/releases/tag/v${VERSION}}"
MIN_OS="${MIN_OS:-14.0}"
LENGTH="$(stat -f%z "$ZIP_PATH")"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

# Build clean HTML release notes from git history since the previous tag, unless NOTES_HTML is provided.
if [ -z "${NOTES_HTML:-}" ]; then
  PREV_TAG="$(git describe --tags --abbrev=0 "v${VERSION}^" 2>/dev/null || git tag --sort=-v:refname | grep -v "^v${VERSION}$" | head -1 || true)"
  RANGE="${PREV_TAG:+${PREV_TAG}..HEAD}"
  ITEMS=""
  while IFS= read -r subj; do
    [ -n "$subj" ] || continue
    escaped="$(printf '%s' "$subj" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"
    ITEMS="${ITEMS}      <li>${escaped}</li>"$'\n'
  done < <(git log ${RANGE:- -n 10} --no-merges --pretty=format:'%s' 2>/dev/null | head -12)

  if [ -n "$ITEMS" ]; then
    NOTES_HTML="<h3>What's new</h3>"$'\n'"    <ul>"$'\n'"${ITEMS}    </ul>"
  else
    NOTES_HTML="<p>Maintenance release of Unhinged ${VERSION}.</p>"
  fi
fi

mkdir -p "$(dirname "$OUT")"
cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Unhinged Releases</title>
    <link>https://github.com/kylemclaren/unhinged/releases</link>
    <description>Updates for Unhinged</description>
    <language>en</language>
    <item>
      <title>Unhinged ${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <link>${RELEASE_PAGE}</link>
      <sparkle:version>${BUILD_NUMBER}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_OS}</sparkle:minimumSystemVersion>
      <description><![CDATA[
    ${NOTES_HTML}
      ]]></description>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:edSignature="${ED_SIGNATURE}"
        length="${LENGTH}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
XML

echo "Wrote $OUT (Unhinged $VERSION, build $BUILD_NUMBER, $LENGTH bytes)"
