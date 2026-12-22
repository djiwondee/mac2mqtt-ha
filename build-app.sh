#!/usr/bin/env zsh
set -euo pipefail

# Without an option: test builds for this Mac, named after the version (Mac2MQTT-HA-beta.1.app), no zips.
# --release: what the GitHub workflow publishes, Mac2MQTT-HA.app and the zips.
RELEASE=0
case "${1:-}" in
  "") ;;
  --release) RELEASE=1 ;;
  *) echo "Usage: $0 [--release]" >&2; exit 2 ;;
esac

NAME="Mac2MQTT-HA"
BUNDLE_ID="io.github.djiwondee.mac2mqtt-ha"
VERSION="$(tr -d '[:space:]' < ./VERSION)"   # the app and the service get it through Plugins/VersionPlugin
# macOS wants plain numbers in the bundle: v2.2.0-beta.1 -> 2.2.0
BUNDLE_VERSION="${VERSION#v}"; BUNDLE_VERSION="${BUNDLE_VERSION%%-*}"

# App und Dienst legen ihre Dateien unter dem Namen aus AppIdentity.swift ab; er muss zum Bundle passen.
grep -qF "name: \"${NAME}\", bundleID: \"${BUNDLE_ID}\"" ./Sources/Mac2MQTTCore/AppIdentity.swift \
  || { echo "NAME oder BUNDLE_ID passt nicht zu AppIdentity.swift" >&2; exit 1; }

SUFFIX=""
# v2.3.0-beta.1 -> -beta.1; a final version has no suffix. Only the file name changes, not the identity.
if (( ! RELEASE )) && [[ "${VERSION}" == *-* ]]; then SUFFIX="-${VERSION#*-}"; fi
APP_NAME="${NAME}${SUFFIX}.app"
# The icon is rendered into a temporary folder; only the finished apps and zips stay in dist.
ICON_WORK="$(mktemp -d "${TMPDIR:-/tmp}/mac2mqtt-ha-icon.XXXXXX")"
ICONSET_DIR="${ICON_WORK}/${NAME}.iconset"
ICON_RENDERER="${ICON_WORK}/render-icon"
ICNS="${ICON_WORK}/AppIcon.icns"
BUILD_DIR="${MAC2MQTT_BUILD_DIR:-/tmp/mac2mqtt-ha-build}"

# Je Prozessor eine eigene App; beide lassen sich auf jedem Mac bauen.
typeset -A OUTPUT_DIRS=(x86_64 "./dist/Intel" arm64 "./dist/AppleSilicon")

typeset -A ASSETS=(x86_64 "${NAME}-Intel_x64.zip" arm64 "${NAME}-ARM.zip")

# Erst alles bauen: schlägt ein Build fehl, bleibt das bisherige dist erhalten.
for ARCH in x86_64 arm64; do
  echo "Building release binaries (${ARCH})..."
  swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}"
done

rm -rf "./dist"
mkdir -p "./dist"

echo "Rendering app icon..."
swiftc -o "${ICON_RENDERER}" ./Sources/Mac2MQTTControl/IconMotif.swift ./IconRenderer/main.swift
mkdir -p "${ICONSET_DIR}"
"${ICON_RENDERER}" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${ICNS}"

# Schleifenkörper nicht eingerückt: das Heredoc-Ende (EOF) muss am Zeilenanfang stehen.
for ARCH in x86_64 arm64; do
APP_DIR="${OUTPUT_DIRS[$ARCH]}/${APP_NAME}"
BIN_DIR="$(swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}" --show-bin-path)"

echo "Creating app bundle (${ARCH})..."
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${BIN_DIR}/mac2mqtt-ha" "${APP_DIR}/Contents/MacOS/mac2mqtt-ha"
cp "${BIN_DIR}/mac2mqtt-had" "${APP_DIR}/Contents/Resources/mac2mqtt-had"
# The updater of 2.1 and earlier checks for the old names before it installs an update.
ln -sf mac2mqtt-ha "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
ln -sf mac2mqtt-had "${APP_DIR}/Contents/Resources/mac2mqttd"
cp "${BIN_DIR}/libMac2MQTTNowPlaying.dylib" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
cp "./mac2mqtt.yaml.example" "${APP_DIR}/Contents/Resources/mac2mqtt.yaml.example"
cp "${ICNS}" "${APP_DIR}/Contents/Resources/AppIcon.icns"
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
  [[ "${FOUND}" == "${ARCH}" ]] || { echo "${APP_DIR}: ${BINARY} ist ${FOUND} statt ${ARCH}" >&2; exit 1; }
done
# Symboltabellen entfernen, das spart rund ein Drittel der Größe.
strip -S -x "${APP_DIR}/Contents/MacOS/mac2mqtt-ha" "${APP_DIR}/Contents/Resources/mac2mqtt-had"

# Ohne Signatur merkt sich macOS die Kamera-Erlaubnis für den Dienst nicht.
codesign --force --sign - --identifier "${BUNDLE_ID}.daemon" "${APP_DIR}/Contents/Resources/mac2mqtt-had"
# Ad-hoc-Signatur: Ohne sie lässt macOS die App keine Mitteilungen senden.
codesign --force --sign - "${APP_DIR}"
echo "Done: ${APP_DIR}"

# Datei für das GitHub-Release; die Update-Suche erkennt sie am Namen (MacArchitecture.assetName).
if (( RELEASE )); then
  ditto -c -k --norsrc --keepParent "${APP_DIR}" "./dist/${ASSETS[$ARCH]}"
fi
done
rm -rf "${ICON_WORK}"
# Left over by older versions of this script.
rm -rf "./dist/${NAME}.iconset" "./dist/icon-1024.png"

echo "Now drag the matching ${APP_NAME} into Applications (Intel: dist/Intel, Apple Silicon: dist/AppleSilicon)."
