#!/usr/bin/env bash
# Crée une identité de signature auto-signée stable « AIM Dev » dans le trousseau login.
# Avec cette identité, les autorisations « Toujours autoriser » du trousseau macOS
# persistent d'un rebuild à l'autre.
set -euo pipefail

NAME="AIM Dev"

if security find-identity -p codesigning 2>/dev/null | grep -q "$NAME"; then
  echo "Identité « $NAME » déjà présente."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = AIM Dev
[v3]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

openssl req -x509 -newkey rsa:2048 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -days 3650 -nodes -config "$TMP/cert.cnf"
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout pass:aimdev -name "$NAME" -legacy
security import "$TMP/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P aimdev -T /usr/bin/codesign -A

echo "Identité « $NAME » créée dans le trousseau login."
