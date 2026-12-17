#!/usr/bin/env bash
set -euo pipefail

# Creates a local self-signed Code Signing certificate ("Teamora Local Dev") in your
# macOS Login Keychain — ZERO Apple Developer Account required!
# Why? Ad-hoc signing works out-of-the-box, while a stable local self-signed certificate
# ensures macOS remembers Camera, Microphone, Screen Recording, and Notification permissions
# across local rebuilds!

CERT_NAME="Teamora Local Dev"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"${CERT_NAME}\""; then
  echo "✅ Local certificate '${CERT_NAME}' already exists in your Keychain!"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cfg" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_dn
x509_extensions    = codesign_ext
prompt             = no

[ req_dn ]
CN = ${CERT_NAME}

[ codesign_ext ]
keyUsage         = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cfg" >/dev/null 2>&1

openssl pkcs12 -export \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout pass:teamora-local >/dev/null 2>&1

echo "==> Importing '${CERT_NAME}' into your login Keychain..."
security import "$TMP_DIR/cert.p12" \
  -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "teamora-local" \
  -T /usr/bin/codesign

echo "==> Marking '${CERT_NAME}' as trusted for code signing (macOS may prompt for your login password)..."
security add-trusted-cert -p codeSign -k "$HOME/Library/Keychains/login.keychain-db" "$TMP_DIR/cert.pem" || true

echo ""
echo "✅ Created '${CERT_NAME}'! Future runs of 'make install' will automatically sign with it."
