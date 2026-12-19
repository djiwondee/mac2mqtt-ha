#!/usr/bin/env zsh
set -euo pipefail

APP_NAME="Mac2MQTT.app"
APP_DIR="./dist/${APP_NAME}"
ICONSET_DIR="./dist/Mac2MQTT.iconset"
ICON_PNG="./dist/icon-1024.png"
BUILD_DIR="${MAC2MQTT_BUILD_DIR:-.build}"

# Universal: eine App für Apple Silicon und Intel (macOS 14+)
ARCH_FLAGS=(--arch arm64 --arch x86_64)
echo "Building universal release binaries (arm64 + x86_64)..."
swift build -c release "${ARCH_FLAGS[@]}" --scratch-path "${BUILD_DIR}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --scratch-path "${BUILD_DIR}" --show-bin-path)"

echo "Creating app bundle..."
rm -rf "./dist"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

echo "Rendering app icon..."
swift ./scripts/render-icon.swift "${ICON_PNG}"

mkdir -p "${ICONSET_DIR}"
cp "${ICON_PNG}" "${ICONSET_DIR}/icon_512x512@2x.png"
sips -z 16 16     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
iconutil -c icns "${ICONSET_DIR}" -o "${APP_DIR}/Contents/Resources/AppIcon.icns"

cp "${BIN_DIR}/mac2mqtt-ui" "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
cp "${BIN_DIR}/mac2mqttd" "${APP_DIR}/Contents/Resources/mac2mqttd"
cp "${BIN_DIR}/libMac2MQTTNowPlaying.dylib" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
cp "./mac2mqtt.yaml.example" "${APP_DIR}/Contents/Resources/mac2mqtt.yaml.example"
chmod +x "${APP_DIR}/Contents/MacOS/mac2mqtt-ui"
chmod +x "${APP_DIR}/Contents/Resources/mac2mqttd"

cat > "${APP_DIR}/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>mac2mqtt-ui</string>
  <key>CFBundleIdentifier</key>
  <string>com.example.mac2mqtt-ui</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleName</key>
  <string>Mac2MQTT</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

# Versionsnummer aus VERSION (wird von der Update-Funktion verglichen)
VERSION="$(tr -d '[:space:]' < ./VERSION)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "${APP_DIR}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VERSION}" "${APP_DIR}/Contents/Info.plist"

# Signieren. Releases tragen ein gleichbleibendes, selbst signiertes Zertifikat ("Mac2MQTT Code Signing"):
# macOS behält dadurch die Freigabe "Lokales Netzwerk" für mac2mqttd über Updates hinweg, und die
# Update-Funktion akzeptiert nur Updates mit demselben Zertifikat. Ohne Zertifikat (z. B. Forks) ad-hoc.
SIGN_ID="${MAC2MQTT_SIGN_IDENTITY:-Mac2MQTT Code Signing}"
SIGN_KC="${MAC2MQTT_SIGN_KEYCHAIN:-$HOME/Library/Application Support/Mac2MQTT-Signing/signing.keychain-db}"
SIGN_ARGS=(--sign -)
if [ -f "${SIGN_KC}" ] && security find-certificate -c "${SIGN_ID}" "${SIGN_KC}" >/dev/null 2>&1; then
  KC_PW="${MAC2MQTT_SIGN_KEYCHAIN_PASSWORD:-}"
  [ -n "${KC_PW}" ] || KC_PW="$(cat "$(dirname "${SIGN_KC}")/keychain-password" 2>/dev/null || true)"
  [ -n "${KC_PW}" ] && security unlock-keychain -p "${KC_PW}" "${SIGN_KC}"
  SIGN_ARGS=(--sign "${SIGN_ID}" --keychain "${SIGN_KC}")
  echo "Signing with: ${SIGN_ID}"
elif [ "${MAC2MQTT_REQUIRE_SIGNING:-0}" = "1" ]; then
  echo "ERROR: signing identity '${SIGN_ID}' not found" >&2
  exit 1
else
  echo "Signing: ad-hoc (no '${SIGN_ID}' identity found)"
fi
codesign --force "${SIGN_ARGS[@]}" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"
codesign --force "${SIGN_ARGS[@]}" --identifier mac2mqttd "${APP_DIR}/Contents/Resources/mac2mqttd"
codesign --force "${SIGN_ARGS[@]}" "${APP_DIR}"
codesign --verify --strict "${APP_DIR}"
echo "Designated requirement: $(codesign -d -r- "${APP_DIR}" 2>&1 | sed -n 's/^designated => //p')"
for f in "${APP_DIR}/Contents/MacOS/mac2mqtt-ui" "${APP_DIR}/Contents/Resources/mac2mqttd" "${APP_DIR}/Contents/Resources/libMac2MQTTNowPlaying.dylib"; do
  echo "$(basename "$f"): $(lipo -archs "$f")"
done

# Release-Zip (Name bleibt Mac2MQTT.zip – die Update-Funktion sucht genau danach)
rm -f ./dist/Mac2MQTT.zip
ditto -c -k --keepParent "${APP_DIR}" ./dist/Mac2MQTT.zip

echo "Done: ${APP_DIR} (Version ${VERSION}) and ./dist/Mac2MQTT.zip"
echo "Now drag ${APP_NAME} into Applications."
