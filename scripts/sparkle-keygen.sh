#!/bin/bash
# Generates a fresh Sparkle 2 EdDSA keypair using Sparkle's official generate_keys tool
# and prints the GitHub Actions secret/variable values to configure once on the repo.
set -euo pipefail

SPARKLE_VERSION="${SPARKLE_VERSION:-2.10.1}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Downloading Sparkle ${SPARKLE_VERSION} tools..."
curl -fsSL "https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-${SPARKLE_VERSION}.tar.xz" \
  | tar -xJ -C "$WORK" ./bin/generate_keys

GEN="$WORK/bin/generate_keys"
KEY_FILE="$WORK/sparkle_ed_private.key"

"$GEN" -x "$KEY_FILE" >/dev/null 2>&1 || {
  # No key in Keychain yet: generate one and export it.
  "$GEN" >/dev/null
  "$GEN" -x "$KEY_FILE" >/dev/null
}

PUB="$("$GEN" -p | tail -1 | tr -d '[:space:]')"
PRIV="$(cat "$KEY_FILE" | tr -d '[:space:]')"

cat <<EOF

Sparkle EdDSA keypair ready. Add these two values to GitHub Actions
(Settings -> Secrets and variables -> Actions -> Secrets):

  SPARKLE_PUBLIC_ED_KEY  = ${PUB}
  SPARKLE_PRIVATE_ED_KEY = ${PRIV}

Or set them directly with gh:

  gh secret set SPARKLE_PUBLIC_ED_KEY  --body "${PUB}"
  gh secret set SPARKLE_PRIVATE_ED_KEY --body "${PRIV}"

Keep SPARKLE_PRIVATE_ED_KEY secret; the public key is embedded in Unhinged.app's Info.plist.
EOF
