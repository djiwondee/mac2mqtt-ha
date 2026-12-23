#!/usr/bin/env zsh
# Checks that an app and the programs in it are signed with this project's certificate and unchanged,
# and prints their designated requirements.
# Usage: verify-signature.sh <app> [SHA-1 fingerprint]; default: the ones pinned in UpdateSignature.swift.
set -euo pipefail

APP="${1:?Usage: $0 <app> [SHA-1 fingerprint]}"
BUNDLE_ID="io.github.djiwondee.mac2mqtt-ha"
if [[ -n "${2:-}" ]]; then
  PINS=("$2")
else
  PINS=($(sed -n '/pinnedCertificates = \[/,/\]/p' "${0:A:h}/../Sources/Mac2MQTTCore/UpdateSignature.swift" | grep -oE '"[0-9A-Fa-f]{40}"' | tr -d '"'))
fi
(( ${#PINS} )) || { echo "No pinned certificate found in UpdateSignature.swift" >&2; exit 1; }
LEAF="(certificate leaf = H\"${(j:" or certificate leaf = H":)PINS}\")"

check() {   # file, requirement
  codesign --verify --strict --all-architectures -R="$2" "$1" || { echo "Wrong signature: $1" >&2; exit 1; }
  echo "${1:t}: $(codesign -d -r- "$1" 2>/dev/null)"
}
check "${APP}/Contents/Resources/libMac2MQTTNowPlaying.dylib" "${LEAF}"
check "${APP}/Contents/Resources/mac2mqtt-had" "identifier \"${BUNDLE_ID}.daemon\" and ${LEAF}"
check "${APP}" "identifier \"${BUNDLE_ID}\" and ${LEAF}"
