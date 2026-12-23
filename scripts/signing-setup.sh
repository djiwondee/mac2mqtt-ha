# Shared by create-signing-certificate.sh and import-signing-certificate.sh, which source it (zsh).
# install_identity puts everything where build-app.sh expects it, in FOLDER, readable by this user only:
#   signing.keychain-db   key and certificate; its password is in the login keychain ("<NAME>", keychain)
#   signing.p12           backup and GitHub secret; password in the login keychain ("<NAME>", p12)
#   certificate.cer       the certificate alone, not secret
# It changes neither the trust settings nor the keychain search list. Passwords go to the tools
# through stdin or the environment, never as arguments, and are never printed.

NAME="Mac2MQTT-HA Code Signing"
FOLDER="${HOME}/Library/Application Support/Mac2MQTT-HA-Signing"
KEYCHAIN="${FOLDER}/signing.keychain-db"
P12="${FOLDER}/signing.p12"
CERTIFICATE="${FOLDER}/certificate.cer"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mac2mqtt-ha-certificate.XXXXXX")"
mkdir -p "${WORK}/home/Library/Preferences" "${WORK}/home/Library/Keychains"
CREATED=()         # files and login keychain entries of this run, removed again if it fails
CREATED_ENTRIES=()
SET_ASIDE=()       # existing files this run renamed, put back if it fails

fail() { echo "$1" >&2; exit 1; }

# The caller sets this as its EXIT trap: undoes an unfinished run.
undo_unfinished() {
  local FILE ACCOUNT
  for FILE in "${CREATED[@]}"; do rm -f "${FILE}"; done
  for ACCOUNT in "${CREATED_ENTRIES[@]}"; do
    security delete-generic-password -s "${NAME}" -a "${ACCOUNT}" >/dev/null 2>&1 || true
  done
  for FILE in "${SET_ASIDE[@]}"; do mv -n "${FILE}${ASIDE_SUFFIX}" "${FILE}"; done
  rm -rf "${WORK}"
}

# Renames an existing file instead of replacing it.
ASIDE_SUFFIX=".old-$(date +%Y%m%d-%H%M%S)"
set_aside() {
  [[ -e "$1" ]] || return 0
  mv -n "$1" "$1${ASIDE_SUFFIX}"
  SET_ASIDE+=("$1")
}

# A password from the login keychain, empty if there is none.
stored() { security find-generic-password -s "${NAME}" -a "$1" -w 2>/dev/null || true; }

# Commands for the signing keychain, read from stdin. The HOME of its own keeps the user's search list.
signing_security() { HOME="${WORK}/home" security -i >/dev/null 2>&1 }

# SHA-1 fingerprint of a PEM certificate, as code signing requirements use it.
sha1_of() { /usr/bin/openssl x509 -in "$1" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d : }

# Signs a small file with the signing keychain and checks the result.
# Arguments: keychain password, SHA-1 fingerprint of the certificate.
test_signature() {
  local FILE="${WORK}/signature-test" RESULT=1
  # Without this check codesign would ask for the password in a window.
  signing_security <<< "unlock-keychain -p $1 \"${KEYCHAIN}\"" || return 1
  if cp /usr/bin/true "${FILE}" \
     && HOME="${WORK}/home" security list-keychains -d user -s "${KEYCHAIN}" \
     && HOME="${WORK}/home" codesign --force --timestamp=none --sign "$2" --keychain "${KEYCHAIN}" "${FILE}" 2>/dev/null \
     && codesign --verify --strict --all-architectures -R="certificate leaf = H\"$2\"" "${FILE}" 2>/dev/null; then
    RESULT=0
  fi
  signing_security <<< "lock-keychain \"${KEYCHAIN}\"" || true
  return ${RESULT}
}

# Sets up FOLDER and the login keychain entries. Arguments: the .p12, its certificate as PEM.
# P12_PASSWORD has to be set, only letters and digits. KEYCHAIN and CERTIFICATE must not exist, and P12
# only if it is the same file.
install_identity() {
  local SOURCE="$1" PEM="$2" SHA1 KEYCHAIN_PASSWORD
  SHA1="$(sha1_of "${PEM}")"
  # A password that is still there is kept, so older copies of the keychain can be opened too.
  KEYCHAIN_PASSWORD="$(stored keychain)"
  [[ -n "${KEYCHAIN_PASSWORD}" ]] || KEYCHAIN_PASSWORD="$(/usr/bin/openssl rand -hex 32)"

  mkdir -p "${FOLDER}"
  chmod 700 "${FOLDER}"
  # -x: the key cannot be exported from the keychain again, only the .p12 carries it.
  CREATED+=("${KEYCHAIN}")
  signing_security <<COMMANDS || true
create-keychain -p ${KEYCHAIN_PASSWORD} "${KEYCHAIN}"
set-keychain-settings -l "${KEYCHAIN}"
import "${SOURCE}" -k "${KEYCHAIN}" -f pkcs12 -P ${P12_PASSWORD} -x -T /usr/bin/codesign
set-key-partition-list -S apple-tool:,apple:,codesign: -s -k ${KEYCHAIN_PASSWORD} "${KEYCHAIN}"
lock-keychain "${KEYCHAIN}"
COMMANDS
  test_signature "${KEYCHAIN_PASSWORD}" "${SHA1}" || fail "Signing with the new keychain does not work."

  if [[ ! -e "${P12}" ]]; then CREATED+=("${P12}"); cp "${SOURCE}" "${P12}"; fi
  CREATED+=("${CERTIFICATE}")
  /usr/bin/openssl x509 -in "${PEM}" -outform DER -out "${CERTIFICATE}"
  chmod 600 "${KEYCHAIN}" "${P12}" "${CERTIFICATE}"

  # Last, and only what is missing or different.
  if [[ -z "$(stored keychain)" ]]; then
    CREATED_ENTRIES+=(keychain)
    security -i >/dev/null <<< "add-generic-password -s \"${NAME}\" -a keychain -w ${KEYCHAIN_PASSWORD}"
  fi
  if [[ "$(stored p12)" != "${P12_PASSWORD}" ]]; then
    [[ -n "$(stored p12)" ]] || CREATED_ENTRIES+=(p12)
    security -i >/dev/null <<< "add-generic-password -U -s \"${NAME}\" -a p12 -w ${P12_PASSWORD}"
  fi
  [[ "$(stored keychain)" == "${KEYCHAIN_PASSWORD}" && "$(stored p12)" == "${P12_PASSWORD}" ]] \
    || fail "The passwords could not be saved in the login keychain."
  CREATED=() CREATED_ENTRIES=() SET_ASIDE=()   # finished, nothing to undo any more
}
