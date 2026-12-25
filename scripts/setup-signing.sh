#!/bin/zsh
# Creates a code-signing identity for local development builds. Run it once per Mac.
#
# macOS ties the Accessibility and Screen Recording grants to the app's code signature. An ad-hoc
# signature is different for every build, so the grants would have to be given again after each
# rebuild. A build signed with the same certificate every time keeps them.
#
# The certificate is self-signed and lives in a keychain of its own, outside the repository and
# outside the login keychain. Nothing is added to the keychain search list and no trust setting is
# changed: the certificate proves nothing to anyone else, it only gives this Mac's builds a stable
# identity. Do not use it to distribute the app.
#
#   scripts/setup-signing.sh           create the identity if it is missing
#   scripts/setup-signing.sh --remove  delete it
set -euo pipefail

dir="$HOME/Library/Application Support/macdow-dev"
keychain="$dir/signing.keychain-db"
password_file="$dir/signing.password"
name="macdow local signing"

if [[ "${1:-}" == "--remove" ]]; then
  [[ -f $keychain ]] && security delete-keychain "$keychain"
  rm -f "$password_file"
  echo "removed the signing identity"
  exit 0
fi

if [[ -f $keychain && -f $password_file ]]; then
  echo "the signing identity already exists: $keychain"
  exit 0
fi

mkdir -p "$dir"
chmod 700 "$dir"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The system LibreSSL writes a PKCS#12 file the keychain can read; newer OpenSSL builds do not by default.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -subj "/CN=$name" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null

password=$(/usr/bin/openssl rand -hex 24)
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$name" \
  -out "$work/identity.p12" -passout "pass:$password"

umask 077
print -r -- "$password" > "$password_file"
security create-keychain -p "$password" "$keychain"
# No timeout and no lock on sleep, so a build never stops to ask for the password.
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
# Lets codesign use the key without a confirmation dialog.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null

echo "created the signing identity \"$name\" in $keychain"
