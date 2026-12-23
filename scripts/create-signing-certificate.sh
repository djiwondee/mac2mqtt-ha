#!/usr/bin/env zsh
# Creates the self-signed code signing certificate of Mac2MQTT-HA, once. build-app.sh signs with it,
# and the updater installs only apps signed with it (Sources/Mac2MQTTCore/UpdateSignature.swift).
#
# Everything stays in FOLDER, readable by this user only:
#   signing.keychain-db   key and certificate; its password is in the login keychain ("<NAME>", keychain)
#   signing.p12           backup and later GitHub secret; password in the login keychain ("<NAME>", p12)
#   certificate.cer       the certificate alone, not secret
# It changes neither the trust settings nor the keychain search list. Passwords go to the tools
# through stdin or the environment, never as arguments, and are never printed.
set -euo pipefail
umask 077

NAME="Mac2MQTT-HA Code Signing"
FOLDER="${HOME}/Library/Application Support/Mac2MQTT-HA-Signing"
KEYCHAIN="${FOLDER}/signing.keychain-db"
P12="${FOLDER}/signing.p12"
CERTIFICATE="${FOLDER}/certificate.cer"

# A new certificate would lock out every installed copy, so an existing one is never replaced.
for FILE in "${KEYCHAIN}" "${P12}" "${CERTIFICATE}"; do
  [[ ! -e "${FILE}" ]] || { echo "There is a certificate already, nothing changed: ${FILE}" >&2; exit 1; }
done
for ACCOUNT in keychain p12; do
  if security find-generic-password -s "${NAME}" -a "${ACCOUNT}" >/dev/null 2>&1; then
    echo "The login keychain already has a password \"${NAME}\" (${ACCOUNT}), nothing changed." >&2; exit 1
  fi
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mac2mqtt-ha-certificate.XXXXXX")"
mkdir -p "${WORK}/home/Library/Preferences" "${WORK}/home/Library/Keychains" "${FOLDER}"
chmod 700 "${FOLDER}"
FINISHED=0
cleanup() {
  rm -rf "${WORK}"
  (( FINISHED )) && return
  # Only what this run created: the checks above made sure that nothing existed before.
  rm -f "${KEYCHAIN}" "${P12}" "${CERTIFICATE}"
  for ACCOUNT in keychain p12; do security delete-generic-password -s "${NAME}" -a "${ACCOUNT}" >/dev/null 2>&1 || true; done
  echo "No certificate was created." >&2
}
trap cleanup EXIT

# Commands for the signing keychain, read from stdin. Their own HOME keeps the user's search list as it is.
signing_security() { HOME="${WORK}/home" security -i >/dev/null }

KEYCHAIN_PASSWORD="$(/usr/bin/openssl rand -hex 32)"
export P12_PASSWORD="$(/usr/bin/openssl rand -hex 32)"

cat > "${WORK}/certificate.cnf" <<CNF
[req]
distinguished_name = name
prompt = no
x509_extensions = extensions
[name]
CN = ${NAME}
[extensions]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

# The key is never on disk without a password.
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 7305 -config "${WORK}/certificate.cnf" \
  -keyout "${WORK}/key.pem" -passout env:P12_PASSWORD -out "${WORK}/certificate.pem" 2>/dev/null
/usr/bin/openssl x509 -in "${WORK}/certificate.pem" -outform DER -out "${CERTIFICATE}"
/usr/bin/openssl pkcs12 -export -name "${NAME}" -inkey "${WORK}/key.pem" -passin env:P12_PASSWORD \
  -in "${WORK}/certificate.pem" -out "${P12}" -passout env:P12_PASSWORD

security -i >/dev/null <<COMMANDS
add-generic-password -s "${NAME}" -a keychain -w ${KEYCHAIN_PASSWORD}
add-generic-password -s "${NAME}" -a p12 -w ${P12_PASSWORD}
COMMANDS
[[ "$(security find-generic-password -s "${NAME}" -a keychain -w)" == "${KEYCHAIN_PASSWORD}" \
   && "$(security find-generic-password -s "${NAME}" -a p12 -w)" == "${P12_PASSWORD}" ]] \
  || { echo "The passwords could not be saved in the login keychain." >&2; exit 1; }

# -x: the key cannot be exported from the keychain again, only the .p12 carries it.
signing_security <<COMMANDS
create-keychain -p ${KEYCHAIN_PASSWORD} "${KEYCHAIN}"
set-keychain-settings -l "${KEYCHAIN}"
import "${P12}" -k "${KEYCHAIN}" -f pkcs12 -P ${P12_PASSWORD} -x -T /usr/bin/codesign
set-key-partition-list -S apple-tool:,apple:,codesign: -s -k ${KEYCHAIN_PASSWORD} "${KEYCHAIN}"
lock-keychain "${KEYCHAIN}"
COMMANDS
chmod 600 "${KEYCHAIN}" "${P12}" "${CERTIFICATE}"

fingerprint() { /usr/bin/openssl x509 -inform DER -in "${CERTIFICATE}" -noout -fingerprint "$1" | cut -d= -f2 | tr -d : }
SHA1="$(fingerprint -sha1)"
security find-identity -p codesigning "${KEYCHAIN}" | grep -q "${SHA1}" \
  || { echo "The keychain does not contain the new identity." >&2; exit 1; }
FINISHED=1

echo "Created \"${NAME}\""
echo "SHA-1:       ${SHA1}"
echo "SHA-256:     $(fingerprint -sha256)"
echo "Keychain:    ${KEYCHAIN}"
echo "Backup:      ${P12}"
echo "Certificate: ${CERTIFICATE}"
