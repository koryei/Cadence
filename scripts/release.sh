#!/bin/bash
# Builds the files for one release: a signed Cadence.app in a disk image, and the
# matching Homebrew cask. Publishes nothing.
#
#   scripts/release.sh 1.0.0 build/engine/whisper_blood
set -euo pipefail

fail() { echo "error: $*" >&2; exit 1; }
[[ $# -eq 2 ]] || fail "usage: scripts/release.sh VERSION ENGINE"
version="$1" engine="$2"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "the version must look like 1.2.3"

signing="${CADENCE_SIGNING:-$HOME/Library/Application Support/Cadence Signing}"
[[ -f "$signing/cadence-signing.p12" ]] || fail "no certificate yet. Run scripts/make_certificate.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
engine="$(cd "$(dirname "$engine")" && pwd)/$(basename "$engine")"
cd "$root"
output="$root/dist/$version"
[[ ! -e "$output" ]] || fail "$output already exists"

work="$(mktemp -d)"
keychain="$work/signing.keychain-db"
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"' EXIT

# A keychain only for this run, so the user's own keychains stay untouched.
keychain_password="$(/usr/bin/openssl rand -hex 24)"
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$signing/cadence-signing.p12" -k "$keychain" \
    -P "$(cat "$signing/password")" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" >/dev/null

# Naming the certificate by its fingerprint rules out picking up another one.
fingerprint="$(/usr/bin/openssl x509 -in "$signing/certificate.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//; s/://g')"
scripts/build_app.sh --engine "$engine" --version "$version" --output "$work/app" \
    --sign "$fingerprint" --keychain "$keychain"
app="$work/app/Cadence.app"

# This is the rule by which macOS recognises later versions as the same app. If
# it does not name the certificate, permissions would be lost with every update.
requirement="$(codesign -d -r- "$app" 2>/dev/null)"
lowercase="$(tr '[:upper:]' '[:lower:]' <<<"$fingerprint")"
[[ "$(tr '[:upper:]' '[:lower:]' <<<"$requirement")" == *"certificate "*"h\"$lowercase\""* ]] ||
    fail "the app would not keep its permissions after an update: $requirement"

image="Cadence-$version.dmg"
mkdir "$work/image" "$work/release"
mv "$app" "$work/image/"
ln -s /Applications "$work/image/Applications"
cp LICENSE "$work/image/Licence.txt"
hdiutil create -quiet -volname "Cadence" -srcfolder "$work/image" -format ULFO "$work/release/$image"
checksum="$(shasum -a 256 "$work/release/$image" | cut -d' ' -f1)"

sed -e "s/@VERSION@/$version/" -e "s/@SHA256@/$checksum/" packaging/cadence.rb.in > "$work/release/cadence.rb"
# Committed as updates/latest.json once the release is out. Installed apps read it there.
printf '{ "version": "%s", "url": "https://github.com/koryei/Cadence/releases/download/v%s/%s", "sha256": "%s" }\n' \
    "$version" "$version" "$image" "$checksum" > "$work/release/latest.json"
mkdir -p dist
mv "$work/release" "$output"
echo "Built $output/$image"
echo "SHA-256: $checksum"
echo "Signed so that macOS recognises updates: $requirement"
