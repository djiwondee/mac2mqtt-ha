#!/usr/bin/env zsh
set -euo pipefail

# Without an option: test builds for this Mac, named after the version (Mac2MQTT-HA-beta.1.app), no zips.
# --release: what the GitHub workflow publishes, Mac2MQTT-HA.app and the zips.
# --compile and --package run only the first or the second half. The workflow uses them to import the
# signing key only once nothing is compiled any more.
#
# Signs with the certificate from scripts/create-signing-certificate.sh. Without one, test builds are
# signed ad hoc and --release fails. To sign with another keychain (GitHub), set
#   MAC2MQTT_SIGNING_KEYCHAIN   path of an unlocked keychain that lets codesign use the key
#   MAC2MQTT_SIGNING_IDENTITY   SHA-1 fingerprint of the certificate, default: the only one in it
RELEASE=0 COMPILE=1 PACKAGE=1
for OPTION in "$@"; do
  case "${OPTION}" in
    --release) RELEASE=1 ;;
    --compile) PACKAGE=0 ;;
    --package) COMPILE=0 ;;
    *) echo "Usage: $0 [--release] [--compile | --package]" >&2; exit 2 ;;
  esac
done
(( COMPILE || PACKAGE )) || { echo "Use either --compile or --package, or neither for both." >&2; exit 2; }

NAME="Mac2MQTT-HA"
BUNDLE_ID="io.github.djiwondee.mac2mqtt-ha"
VERSION="$(tr -d '[:space:]' < ./VERSION)"   # the app and the service get it through Plugins/VersionPlugin
# macOS wants plain numbers in the bundle: v2.2.0-beta.1 -> 2.2.0
BUNDLE_VERSION="${VERSION#v}"; BUNDLE_VERSION="${BUNDLE_VERSION%%-*}"

# The app and the service name their files after AppIdentity.swift, so it has to match the bundle.
grep -qF "name: \"${NAME}\", bundleID: \"${BUNDLE_ID}\"" ./Sources/Mac2MQTTCore/AppIdentity.swift \
  || { echo "NAME or BUNDLE_ID does not match AppIdentity.swift" >&2; exit 1; }

SUFFIX=""
# v2.3.0-beta.1 -> -beta.1; a final version has no suffix. Only the file name changes, not the identity.
if (( ! RELEASE )) && [[ "${VERSION}" == *-* ]]; then SUFFIX="-${VERSION#*-}"; fi
APP_NAME="${NAME}${SUFFIX}.app"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mac2mqtt-ha-build.XXXXXX")"   # icon and signing, removed at the end
BUILD_DIR="${MAC2MQTT_BUILD_DIR:-/tmp/mac2mqtt-ha-build}"
STAGE="${BUILD_DIR}/stage"   # what --compile leaves for --package

# One app per processor; both can be built on any Mac.
typeset -A OUTPUT_DIRS=(x86_64 "./dist/Intel" arm64 "./dist/AppleSilicon")

typeset -A ASSETS=(x86_64 "${NAME}-Intel_x64.zip" arm64 "${NAME}-ARM.zip")

SIGNING_KEYCHAIN="${MAC2MQTT_SIGNING_KEYCHAIN:-}"
LOCAL_KEYCHAIN="${HOME}/Library/Application Support/Mac2MQTT-HA-Signing/signing.keychain-db"
LOCAL_KEYCHAIN_OPEN=0
# codesign finds a key only through the keychain search list. In a HOME of its own the list holds just
# the signing keychain, and the user's list stays as it is.
SIGNING_HOME="${WORK}/home"
cleanup() {
  if (( LOCAL_KEYCHAIN_OPEN )); then HOME="${SIGNING_HOME}" security lock-keychain "${LOCAL_KEYCHAIN}" || true; fi
  rm -rf "${WORK}"
}
trap cleanup EXIT

# Before the long build, not after it.
if (( RELEASE && PACKAGE )) && [[ -z "${SIGNING_KEYCHAIN}" && ! -f "${LOCAL_KEYCHAIN}" ]]; then
  echo "No signing certificate. --release needs it, see scripts/create-signing-certificate.sh." >&2; exit 1
fi

if (( COMPILE )); then
rm -rf "${STAGE}"
for ARCH in x86_64 arm64; do
  echo "Building release binaries (${ARCH})..."
  swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}/${ARCH}"
  BIN_DIR="$(swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}/${ARCH}" --show-bin-path)"
  mkdir -p "${STAGE}/${ARCH}"
  cp "${BIN_DIR}/mac2mqtt-ha" "${BIN_DIR}/mac2mqtt-had" "${BIN_DIR}/libMac2MQTTNowPlaying.dylib" "${STAGE}/${ARCH}/"
done

echo "Rendering app icon..."
ICONSET_DIR="${WORK}/${NAME}.iconset"
swiftc -o "${WORK}/render-icon" ./Sources/Mac2MQTTControl/IconMotif.swift ./IconRenderer/main.swift
mkdir -p "${ICONSET_DIR}"
"${WORK}/render-icon" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${STAGE}/AppIcon.icns"
echo "${VERSION}" > "${STAGE}/VERSION"   # last, so it marks a complete stage
fi
(( PACKAGE )) || { echo "Compiled ${VERSION}, continue with --package."; exit 0; }

[[ "$(cat "${STAGE}/VERSION" 2>/dev/null)" == "${VERSION}" ]] \
  || { echo "${STAGE} does not contain ${VERSION}, run --compile first." >&2; exit 1; }

IDENTITY="-"   # ad hoc
if [[ -n "${SIGNING_KEYCHAIN}" || -f "${LOCAL_KEYCHAIN}" ]]; then
  mkdir -p "${SIGNING_HOME}/Library/Preferences" "${SIGNING_HOME}/Library/Keychains"
  if [[ -z "${SIGNING_KEYCHAIN}" ]]; then
    SIGNING_KEYCHAIN="${LOCAL_KEYCHAIN}"
    PASSWORD="$(security find-generic-password -s "Mac2MQTT-HA Code Signing" -a keychain -w)" \
      || { echo "The password of the signing keychain is not in the login keychain." >&2; exit 1; }
    LOCAL_KEYCHAIN_OPEN=1
    # Through stdin, so the password does not show up in the process list.
    HOME="${SIGNING_HOME}" security -i >/dev/null <<< "unlock-keychain -p ${PASSWORD} \"${SIGNING_KEYCHAIN}\""
    unset PASSWORD
  fi
  HOME="${SIGNING_HOME}" security list-keychains -d user -s "${SIGNING_KEYCHAIN}"
  IDENTITY="${MAC2MQTT_SIGNING_IDENTITY:-$(HOME="${SIGNING_HOME}" security find-identity -p codesigning "${SIGNING_KEYCHAIN}" \
    | awk '$2 ~ /^[0-9A-F]+$/ && length($2) == 40 { print $2 }' | sort -u)}"
  [[ "${IDENTITY}" =~ '^[0-9A-Fa-f]{40}$' ]] \
    || { echo "Expected exactly one signing identity in ${SIGNING_KEYCHAIN}." >&2; exit 1; }
  echo "Signing with certificate ${IDENTITY}"
else
  echo "No signing certificate, signing ad hoc. The updater does not install such a build."
fi

sign() {
  if [[ "${IDENTITY}" == "-" ]]; then codesign --force --sign - "$@"; return; fi
  HOME="${SIGNING_HOME}" codesign --force --timestamp=none --sign "${IDENTITY}" --keychain "${SIGNING_KEYCHAIN}" "$@"
}

rm -rf "./dist"
mkdir -p "./dist"

# The loop body is not indented: the end of the heredoc (EOF) has to be at the start of the line.
for ARCH in x86_64 arm64; do
APP_DIR="${OUTPUT_DIRS[$ARCH]}/${APP_NAME}"
BIN_DIR="${STAGE}/${ARCH}"

echo "Creating app bundle (${ARCH})..."
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${BIN_DIR}/mac2mqtt-ha" "${APP_DIR}/Contents/MacOS/mac2mqtt-ha"
cp "${BIN_DIR}/mac2mqtt-had" "${APP_DIR}/Contents/Resources/mac2mqtt-had"
# The updater of 2.1 and earlier checks for the old names before it installs an update.
ln -sf mac2mqtt-ha "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
ln -sf mac2mqtt-had "${APP_DIR}/Contents/Resources/mac2mqttd"
cp "${BIN_DIR}/libMac2MQTTNowPlaying.dylib" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
cp "./mac2mqtt.yaml.example" "${APP_DIR}/Contents/Resources/mac2mqtt.yaml.example"
cp "${STAGE}/AppIcon.icns" "${APP_DIR}/Contents/Resources/AppIcon.icns"
cp -R ./Localization/*.lproj "${APP_DIR}/Contents/Resources/"
chmod +x "${APP_DIR}/Contents/MacOS/mac2mqtt-ha"
chmod +x "${APP_DIR}/Contents/Resources/mac2mqtt-had"

cat > "${APP_DIR}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>mac2mqtt-ha</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleName</key>
  <string>${NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${BUNDLE_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUNDLE_VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

for BINARY in MacOS/mac2mqtt-ha Resources/mac2mqtt-had Resources/libMac2MQTTNowPlaying.dylib; do
  FOUND="$(lipo -archs "${APP_DIR}/Contents/${BINARY}")"
  [[ "${FOUND}" == "${ARCH}" ]] || { echo "${APP_DIR}: ${BINARY} is ${FOUND}, not ${ARCH}" >&2; exit 1; }
done
# Without symbol tables the programs are about a third smaller.
strip -S -x "${APP_DIR}/Contents/MacOS/mac2mqtt-ha" "${APP_DIR}/Contents/Resources/mac2mqtt-had"

# From the inside out: the app's signature seals the library and the service.
sign "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
# Without a signature macOS does not remember the camera permission for the service.
sign --identifier "${BUNDLE_ID}.daemon" "${APP_DIR}/Contents/Resources/mac2mqtt-had"
# Without a signature macOS does not let the app send notifications.
# The hardened runtime keeps other programs from loading code into the app and using its permission to record the screen.
sign --options runtime "${APP_DIR}"

if [[ "${IDENTITY}" == "-" ]]; then
  codesign --verify --strict "${APP_DIR}"
elif (( RELEASE )); then
  ./scripts/verify-signature.sh "${APP_DIR}"   # against the certificates the updater accepts
else
  ./scripts/verify-signature.sh "${APP_DIR}" "${IDENTITY}"
fi
echo "Done: ${APP_DIR}"

# File for the GitHub release; the update check recognizes it by its name (MacArchitecture.assetName).
if (( RELEASE )); then
  ditto -c -k --norsrc --keepParent "${APP_DIR}" "./dist/${ASSETS[$ARCH]}"
fi
done

echo "Now drag the matching ${APP_NAME} into Applications (Intel: dist/Intel, Apple Silicon: dist/AppleSilicon)."
