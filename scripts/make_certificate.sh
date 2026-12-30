#!/bin/bash
# Creates the free, self-made certificate that every Cadence release is signed
# with. Run it once, ever.
#
# macOS remembers permissions for "the app signed by this certificate". Signing
# with a different one makes Cadence a stranger: everyone would have to allow
# Accessibility again. So keep a backup of the folder this creates, somewhere
# private. Anyone who has it can make apps that pass for Cadence.
set -euo pipefail
umask 077

folder="${CADENCE_SIGNING:-$HOME/Library/Application Support/Cadence Signing}"
[[ ! -e "$folder" ]] || {
    echo "error: $folder already exists. Keep using that certificate." >&2
    exit 1
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat > "$work/request.cnf" <<'TEXT'
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = Cadence Open Source
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
TEXT

# Twenty years, because replacing the certificate resets everyone's permissions.
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 7300 \
    -config "$work/request.cnf" -keyout "$work/key.pem" -out "$work/certificate.pem" 2>/dev/null

mkdir -p "$work/new"
/usr/bin/openssl rand -hex 24 > "$work/new/password"
/usr/bin/openssl pkcs12 -export -name "Cadence Open Source" \
    -inkey "$work/key.pem" -in "$work/certificate.pem" \
    -passout "file:$work/new/password" -out "$work/new/cadence-signing.p12"
cp "$work/certificate.pem" "$work/new/certificate.pem"
mv "$work/new" "$folder"
echo "Created the certificate in: $folder"
echo "Make a private backup of that folder now. Never commit it."
