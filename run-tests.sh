#!/usr/bin/env zsh
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(tr -d '[:space:]' < VERSION)"
grep -qF "let daemonVersion = \"${VERSION}\"" Sources/Mac2MQTTDaemon/main.swift || {
  echo "daemonVersion in Sources/Mac2MQTTDaemon/main.swift does not match VERSION (${VERSION})" >&2; exit 1; }

# Ohne Xcode (nur Command Line Tools) findet SwiftPM das Testing-Framework nicht von selbst.
DEV_DIR="$(xcode-select -p)"
FLAGS=()
if [[ "${DEV_DIR}" == */CommandLineTools ]]; then
  FW="${DEV_DIR}/Library/Developer/Frameworks"
  FLAGS=(-Xswiftc -F -Xswiftc "${FW}" -Xlinker -F -Xlinker "${FW}" -Xlinker -rpath -Xlinker "${FW}"
         -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays
         -Xlinker -rpath -Xlinker "${DEV_DIR}/Library/Developer/usr/lib" --disable-xctest)
fi
swift test --scratch-path .build/tests ${FLAGS[@]} "$@"
