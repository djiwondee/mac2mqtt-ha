#!/usr/bin/env zsh
# Creates the self-signed code signing certificate of Mac2MQTT-HA, once. build-app.sh signs with it,
# and the updater installs only apps signed with it (Sources/Mac2MQTTCore/UpdateSignature.swift).
# signing-setup.sh says what is stored where. To set up an existing certificate again from its .p12, use
# import-signing-certificate.sh instead.
set -euo pipefail
umask 077

source "${0:A:h}/signing-setup.sh"
trap undo_unfinished EXIT

# A new certificate would lock out every installed copy, so an existing one is never replaced.
for FILE in "${KEYCHAIN}" "${P12}" "${CERTIFICATE}"; do
  [[ ! -e "${FILE}" ]] || fail "There is a certificate already, nothing changed: ${FILE}"
done
for ACCOUNT in keychain p12; do
  if security find-generic-password -s "${NAME}" -a "${ACCOUNT}" >/dev/null 2>&1; then
    fail "The login keychain already has a password \"${NAME}\" (${ACCOUNT}), nothing changed."
  fi
done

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
/usr/bin/openssl pkcs12 -export -name "${NAME}" -inkey "${WORK}/key.pem" -passin env:P12_PASSWORD \
  -in "${WORK}/certificate.pem" -out "${WORK}/signing.p12" -passout env:P12_PASSWORD

install_identity "${WORK}/signing.p12" "${WORK}/certificate.pem"

echo "Created \"${NAME}\""
echo "SHA-1:       $(sha1_of "${WORK}/certificate.pem")"
echo "SHA-256:     $(/usr/bin/openssl x509 -in "${WORK}/certificate.pem" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d :)"
echo "Keychain:    ${KEYCHAIN}"
echo "Backup:      ${P12}"
echo "Certificate: ${CERTIFICATE}"
