#!/bin/bash
set -euo pipefail

NAME="Taschenmesser Local"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists."
    exit 0
fi

DIR="$(mktemp -d)"
trap 'rm -rf "$DIR"' EXIT
PASSWORD="$(/usr/bin/openssl rand -hex 16)"

cat > "$DIR/cert.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $NAME
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$DIR/cert.conf" \
    -keyout "$DIR/key.pem" -out "$DIR/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$DIR/key.pem" -in "$DIR/cert.pem" \
    -out "$DIR/cert.p12" -passout "pass:$PASSWORD"
security import "$DIR/cert.p12" -P "$PASSWORD" -x -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\". The first build asks for your login password: choose \"Always Allow\"."
