#!/usr/bin/env zsh
set -euo pipefail

# Local builds are betas that install next to a release (own name, settings, service and
# Home Assistant device). GitHub Actions, or --release, builds the release identity.
if [[ "${GITHUB_ACTIONS:-}" == "true" || "${1:-}" == "--release" ]]; then
  NAME="Mac2MQTT-HA"
  BUNDLE_ID="io.github.djiwondee.mac2mqtt-ha"
  SWIFT_FLAGS=()
  ASSET_SUFFIX=""
else
  NAME="Mac2MQTT-HA-Beta"
  BUNDLE_ID="io.github.djiwondee.mac2mqtt-ha-beta"
  SWIFT_FLAGS=(-Xswiftc -DMAC2MQTT_BETA)
  ASSET_SUFFIX="-Beta"
fi
VERSION="$(tr -d '[:space:]' < ./VERSION)"   # App und Dienst bekommen sie über Plugins/VersionPlugin

# App und Dienst legen ihre Dateien unter dem Namen aus AppIdentity.swift ab; er muss zum Bundle passen.
grep -qF "name: \"${NAME}\", bundleID: \"${BUNDLE_ID}\"" ./Sources/Mac2MQTTCore/AppIdentity.swift \
  || { echo "NAME oder BUNDLE_ID passt nicht zu AppIdentity.swift" >&2; exit 1; }

APP_NAME="${NAME}.app"
ICONSET_DIR="./dist/${NAME}.iconset"
ICON_PNG="./dist/icon-1024.png"
ICON_RENDERER="${TMPDIR:-/tmp}/mac2mqtt-ha-render-icon"
ICNS="./dist/AppIcon.icns"
BUILD_DIR="${MAC2MQTT_BUILD_DIR:-/tmp/mac2mqtt-ha-build}${ASSET_SUFFIX:l}"

# Je Prozessor eine eigene App; beide lassen sich auf jedem Mac bauen.
typeset -A OUTPUT_DIRS=(x86_64 "./dist/Intel" arm64 "./dist/AppleSilicon")

typeset -A ASSETS=(x86_64 "${NAME}-Intel_x64.zip" arm64 "${NAME}-ARM.zip")   # the beta's names never match a release asset

# Erst alles bauen: schlägt ein Build fehl, bleibt das bisherige dist erhalten.
for ARCH in x86_64 arm64; do
  echo "Building release binaries (${ARCH})..."
  swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}" "${SWIFT_FLAGS[@]}"
done

rm -rf "./dist"
mkdir -p "./dist"

echo "Rendering app icon..."
swiftc -o "${ICON_RENDERER}" ./Sources/Mac2MQTTControl/IconMotif.swift ./IconRenderer/main.swift
mkdir -p "${ICONSET_DIR}"
"${ICON_RENDERER}" "${ICONSET_DIR}"
rm -f "${ICON_RENDERER}"
cp "${ICONSET_DIR}/icon_512x512@2x.png" "${ICON_PNG}"
iconutil -c icns "${ICONSET_DIR}" -o "${ICNS}"

# Schleifenkörper nicht eingerückt: das Heredoc-Ende (EOF) muss am Zeilenanfang stehen.
for ARCH in x86_64 arm64; do
APP_DIR="${OUTPUT_DIRS[$ARCH]}/${APP_NAME}"
BIN_DIR="$(swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}" "${SWIFT_FLAGS[@]}" --show-bin-path)"

echo "Creating app bundle (${ARCH})..."
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${BIN_DIR}/mac2mqtt-ui" "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
cp "${BIN_DIR}/mac2mqttd" "${APP_DIR}/Contents/Resources/mac2mqttd"
cp "${BIN_DIR}/libMac2MQTTNowPlaying.dylib" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
cp "./mac2mqtt.yaml.example" "${APP_DIR}/Contents/Resources/mac2mqtt.yaml.example"
cp "${ICNS}" "${APP_DIR}/Contents/Resources/AppIcon.icns"
cp -R ./Localization/*.lproj "${APP_DIR}/Contents/Resources/"
chmod +x "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
chmod +x "${APP_DIR}/Contents/Resources/mac2mqttd"

cat > "${APP_DIR}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>mac2mqtt-ui</string>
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
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

for BINARY in MacOS/mac2mqtt-ui Resources/mac2mqttd Resources/libMac2MQTTNowPlaying.dylib; do
  FOUND="$(lipo -archs "${APP_DIR}/Contents/${BINARY}")"
  [[ "${FOUND}" == "${ARCH}" ]] || { echo "${APP_DIR}: ${BINARY} ist ${FOUND} statt ${ARCH}" >&2; exit 1; }
done
# Symboltabellen entfernen, das spart rund ein Drittel der Größe.
strip -S -x "${APP_DIR}/Contents/MacOS/mac2mqtt-ui" "${APP_DIR}/Contents/Resources/mac2mqttd"

# Ohne Signatur merkt sich macOS die Kamera-Erlaubnis für den Dienst nicht.
codesign --force --sign - --identifier "${BUNDLE_ID}.daemon" "${APP_DIR}/Contents/Resources/mac2mqttd"
# Ad-hoc-Signatur: Ohne sie lässt macOS die App keine Mitteilungen senden.
codesign --force --sign - "${APP_DIR}"
echo "Done: ${APP_DIR}"

# Datei für das GitHub-Release; die Update-Suche erkennt sie am Namen (MacArchitecture.assetName).
ditto -c -k --norsrc --keepParent "${APP_DIR}" "./dist/${ASSETS[$ARCH]}"
done
rm "${ICNS}"

echo "Now drag the matching ${APP_NAME} into Applications (Intel: dist/Intel, Apple Silicon: dist/AppleSilicon)."
