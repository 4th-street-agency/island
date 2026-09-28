#!/bin/bash
# Creates a self-signed "Island Local Signing" code signing identity in the login keychain.
# With it, macOS keeps Island's permissions across rebuilds. Without it, builds are ad-hoc signed.
set -euo pipefail
NAME="Island Local Signing"
if security find-identity -v -p codesigning | grep -q "\"$NAME\""; then
  echo "$NAME already exists"; exit 0
fi
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf"
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout pass:island
security import "$TMP/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P island -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k "$HOME/Library/Keychains/login.keychain-db" "$TMP/cert.pem"
security find-identity -v -p codesigning | grep "$NAME"
