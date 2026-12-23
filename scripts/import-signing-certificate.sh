#!/usr/bin/env zsh
# Sets up the code signing certificate again from its .p12 backup, on a new Mac or after the folder or
# the login keychain entries were lost. Afterwards everything is as create-signing-certificate.sh left it
# (see signing-setup.sh), and build-app.sh can sign.
# Usage: import-signing-certificate.sh <signing.p12>
#
# It asks for the password of the .p12, unless the login keychain still has it. Before it writes
# anything, it checks the password, that the file holds the key, and that the updater accepts the
# certificate (UpdateSignature.swift). A setup that works is left alone. Files of one that does not work
# are renamed (.old-<date>), never replaced.
set -euo pipefail
umask 077

SCRIPTS="${0:A:h}"
SOURCE="${1:?Usage: $0 <signing.p12>}"
SOURCE="${SOURCE:A}"
source "${SCRIPTS}/signing-setup.sh"
trap undo_unfinished EXIT

[[ -f "${SOURCE}" ]] || fail "File not found: ${SOURCE}"

read_certificate() {   # fails if P12_PASSWORD is wrong
  /usr/bin/openssl pkcs12 -in "${SOURCE}" -nokeys -passin env:P12_PASSWORD -out "${WORK}/certificate.pem" 2>/dev/null
}

export P12_PASSWORD="$(stored p12)"
if [[ -z "${P12_PASSWORD}" ]] || ! read_certificate; then
  printf "Password of the .p12 (not shown): " >&2
  IFS= read -rs P12_PASSWORD || true
  echo >&2
  # What create-signing-certificate.sh makes. Other characters could be read as part of a command.
  [[ "${P12_PASSWORD}" =~ '^[0-9a-f]{64}$' ]] || fail "That is not the password: it has 64 characters, 0-9 and a-f."
  read_certificate || fail "The password does not open the file, or the file is damaged: ${SOURCE}"
fi

# The key goes through the pipe only, never to the disk.
KEY="$(/usr/bin/openssl pkcs12 -in "${SOURCE}" -nocerts -nodes -passin env:P12_PASSWORD 2>/dev/null \
  | /usr/bin/openssl pkey -pubout 2>/dev/null || true)"
[[ -n "${KEY}" && "${KEY}" == "$(/usr/bin/openssl x509 -in "${WORK}/certificate.pem" -noout -pubkey)" ]] \
  || fail "The file does not contain the private key of the certificate: ${SOURCE}"

SHA1="$(sha1_of "${WORK}/certificate.pem")"
sed -n '/pinnedCertificates = \[/,/\]/p' "${SCRIPTS}/../Sources/Mac2MQTTCore/UpdateSignature.swift" | grep -qi "\"${SHA1}\"" \
  || fail "The updater does not accept this certificate, nothing changed: ${SHA1}"

if [[ -e "${KEYCHAIN}" ]]; then
  PASSWORD="$(stored keychain)"
  if [[ -n "${PASSWORD}" ]] && test_signature "${PASSWORD}" "${SHA1}"; then
    fail "The certificate is set up already and signing works, nothing changed: ${FOLDER}"
  fi
  unset PASSWORD
  echo "The signing keychain that is there does not work, it is renamed: ${KEYCHAIN}${ASIDE_SUFFIX}"
  set_aside "${KEYCHAIN}"
fi
set_aside "${CERTIFICATE}"
cmp -s "${SOURCE}" "${P12}" || set_aside "${P12}"

install_identity "${SOURCE}" "${WORK}/certificate.pem"

echo "\"${NAME}\" is set up again, a test signature was made and checked."
echo "SHA-1:  ${SHA1}"
echo "Folder: ${FOLDER}"
