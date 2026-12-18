#!/usr/bin/env zsh
set -euo pipefail

APP_NAME="Mac2MQTT.app"
ICONSET_DIR="./dist/Mac2MQTT.iconset"
ICON_PNG="./dist/icon-1024.png"
ICON_SWIFT="./dist/render-icon.swift"
ICNS="./dist/AppIcon.icns"
BUILD_DIR="${MAC2MQTT_BUILD_DIR:-/tmp/mac2mqtt-main-build}"

# Je Prozessor eine eigene App; beide lassen sich auf jedem Mac bauen.
typeset -A OUTPUT_DIRS=(x86_64 "./dist/Intel" arm64 "./dist/AppleSilicon")

# Erst alles bauen: schlägt ein Build fehl, bleibt das bisherige dist erhalten.
for ARCH in x86_64 arm64; do
  echo "Building release binaries (${ARCH})..."
  swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}"
done

rm -rf "./dist"
mkdir -p "./dist"

echo "Rendering app icon..."
cat > "${ICON_SWIFT}" <<'EOF'
import AppKit

// Festes Bitmap statt NSImage.lockFocus: das lieferte auf Retina-Macs 2048 statt 1024 Pixel.
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("No graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = context
NSColor.black.set()

// NSBezierPath nutzt die eigene Linienstärke, nicht die des Grafikkontexts.
func stroke(_ path: NSBezierPath) {
    path.lineWidth = 62
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    path.stroke()
}

func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * 1024.0, y: y * 1024.0) }
func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x * 1024.0, y: y * 1024.0, width: w * 1024.0, height: h * 1024.0)
}

// Outer hybrid shell.
let outer = NSBezierPath(roundedRect: r(0.08, 0.08, 0.84, 0.84), xRadius: 0.2 * 1024.0, yRadius: 0.2 * 1024.0)
stroke(outer)

// Finder-like split.
let split = NSBezierPath()
split.move(to: p(0.5, 0.14))
split.line(to: p(0.5, 0.86))
stroke(split)

// Left eye + smile.
NSBezierPath(ovalIn: r(0.30, 0.60, 0.08, 0.08)).fill()
let smile = NSBezierPath()
smile.move(to: p(0.28, 0.36))
smile.curve(to: p(0.44, 0.33), controlPoint1: p(0.33, 0.30), controlPoint2: p(0.39, 0.30))
stroke(smile)

// Right remote ring + center.
stroke(NSBezierPath(ovalIn: r(0.58, 0.56, 0.20, 0.20)))
NSBezierPath(ovalIn: r(0.66, 0.64, 0.04, 0.04)).fill()

// Remote lower buttons.
NSBezierPath(ovalIn: r(0.61, 0.34, 0.06, 0.06)).fill()
NSBezierPath(ovalIn: r(0.71, 0.34, 0.06, 0.06)).fill()

context.flushGraphics()
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: "./dist/icon-1024.png"))
EOF

swift "${ICON_SWIFT}"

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
iconutil -c icns "${ICONSET_DIR}" -o "${ICNS}"

# Schleifenkörper nicht eingerückt: das Heredoc-Ende (EOF) muss am Zeilenanfang stehen.
for ARCH in x86_64 arm64; do
APP_DIR="${OUTPUT_DIRS[$ARCH]}/${APP_NAME}"
BIN_DIR="$(swift build -c release --arch "${ARCH}" --scratch-path "${BUILD_DIR}" --show-bin-path)"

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

for BINARY in MacOS/mac2mqtt-ui Resources/mac2mqttd Resources/libMac2MQTTNowPlaying.dylib; do
  FOUND="$(lipo -archs "${APP_DIR}/Contents/${BINARY}")"
  [[ "${FOUND}" == "${ARCH}" ]] || { echo "${APP_DIR}: ${BINARY} ist ${FOUND} statt ${ARCH}" >&2; exit 1; }
done
echo "Done: ${APP_DIR}"
done
rm "${ICNS}"

echo "Now drag the matching ${APP_NAME} into Applications (Intel: dist/Intel, Apple Silicon: dist/AppleSilicon)."
