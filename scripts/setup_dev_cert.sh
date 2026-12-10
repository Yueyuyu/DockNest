#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="DockNest Dev"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "${CERT_NAME}"; then
  echo "Certificate '${CERT_NAME}' already exists in your keychain."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

cat > "${TMP_DIR}/cert.cfg" <<EOF
[ req ]
distinguished_name = req_dn
x509_extensions = v3_codesign
prompt = no

[ req_dn ]
CN = ${CERT_NAME}

[ v3_codesign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "${TMP_DIR}/key.pem" \
  -out "${TMP_DIR}/cert.pem" \
  -days 3650 \
  -config "${TMP_DIR}/cert.cfg" >/dev/null 2>&1

/usr/bin/openssl pkcs12 -export \
  -inkey "${TMP_DIR}/key.pem" \
  -in "${TMP_DIR}/cert.pem" \
  -out "${TMP_DIR}/cert.p12" \
  -passout pass:docknest >/dev/null 2>&1

echo "==> Importing '${CERT_NAME}' into login keychain (macOS may prompt for your login password)..."
security import "${TMP_DIR}/cert.p12" -k "${HOME}/Library/Keychains/login.keychain-db" -P docknest -T /usr/bin/codesign

echo "==> Marking '${CERT_NAME}' as trusted for code signing..."
security add-trusted-cert -r trustRoot -p codeSign -k "${HOME}/Library/Keychains/login.keychain-db" "${TMP_DIR}/cert.pem"

echo "==> Done! Future runs of ./scripts/build_app.sh will auto-sign with '${CERT_NAME}'"
echo "    so macOS Accessibility permission stays intact across rebuilds."
