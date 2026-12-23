#!/usr/bin/env bash
# Imports the signing key into a temporary keychain, signs and packages what `build-app.sh --compile`
# left, and deletes the keychain again. Needs RUNNER_TEMP, P12 (base64) and P12_PASSWORD.
set -euo pipefail
umask 077

p12="$P12" p12_password="$P12_PASSWORD"
unset P12 P12_PASSWORD   # not for the programs started below
folder="$RUNNER_TEMP/signing"
keychain="$folder/signing.keychain-db"
rm -rf "$folder"
mkdir -p "$folder/home/Library/Preferences" "$folder/home/Library/Keychains"
trap 'rm -rf "$folder"' EXIT

/usr/bin/base64 -D <<< "$p12" > "$folder/signing.p12"
password="$(/usr/bin/openssl rand -hex 32)"
# Through stdin, so the passwords do not show up in the process list. The HOME of its own keeps the
# runner's keychain search list as it is.
HOME="$folder/home" security -i >/dev/null <<COMMANDS
create-keychain -p $password "$keychain"
set-keychain-settings "$keychain"
unlock-keychain -p $password "$keychain"
import "$folder/signing.p12" -k "$keychain" -f pkcs12 -P "$p12_password" -x -T /usr/bin/codesign
set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $password "$keychain"
COMMANDS
rm -f "$folder/signing.p12"

MAC2MQTT_SIGNING_KEYCHAIN="$keychain" ./build-app.sh --release --package
