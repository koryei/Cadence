#!/bin/bash
# Checks that a release can be packaged, without the certificate that signs the real
# ones. For build servers.
#
#   scripts/check_packaging.sh
#
# That certificate stays offline and never goes on a build server (see the Risks in
# PLAN.md), so this makes a throwaway one with scripts/make_certificate.sh and repeats
# the disk image steps of scripts/release.sh with a version nobody ships. What it proves
# is the packaging around the signing: that the app is signed, that the rule macOS uses
# to recognise later versions names that certificate, and that the image holds what a
# person who opens it needs. Nothing is published, no network is used, and nothing of
# the owner's is read.
set -euo pipefail

fail() { echo "error: $*" >&2; exit 1; }

# Every step below is macOS work, so say it at the top rather than halfway through.
[[ "$(uname -s)" == Darwin ]] || fail "this only works on a Mac"
cd "$(cd "$(dirname "$0")/.." && pwd)"

version=99.9.9

# A plain comparison is enough: this only has to catch a pasted path, and the export
# below is what actually keeps every later command inside this run's folder. The folder
# itself and anything inside it are both refused.
private_signing="$HOME/Library/Application Support/Cadence Signing"
given="${CADENCE_SIGNING:-}"
[[ "${given%/}" != "$private_signing" && "${given%/}/" != "$private_signing"/* ]] ||
    fail "CADENCE_SIGNING points at the real signing folder, which this check never reads"

work="$(mktemp -d)"
keychain="$work/test.keychain-db"
mountpoint="$work/mounted"
attached=false
known=()

clean_up() {
    # A volume left mounted would break the next run on this build server, so it comes
    # off first, by force if something still holds it.
    if $attached; then
        hdiutil detach -quiet "$mountpoint" >/dev/null 2>&1 ||
            hdiutil detach -force -quiet "$mountpoint" >/dev/null 2>&1 || true
    fi
    # The list of keychains this Mac searches is put back before the keychain goes, so a
    # run that died halfway still leaves the search as it was.
    if [[ ${#known[@]} -gt 0 ]]; then
        security list-keychains -d user -s "${known[@]}" >/dev/null 2>&1 || true
    fi
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap clean_up EXIT

# A keychain of its own, with a password made here, so the keychains this Mac already
# has are never touched.
keychain_password="$(/usr/bin/openssl rand -hex 24)"
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"

# The certificate is made inside $work and deleted with it, so nobody can ship anything
# signed with it and the owner's folder is not needed to run this.
export CADENCE_SIGNING="$work/signing"
[[ "$CADENCE_SIGNING" == "$work"/* ]] || fail "the signing folder left $work"
scripts/make_certificate.sh >/dev/null ||
    fail "make_certificate.sh did not make a certificate in $CADENCE_SIGNING"

security import "$CADENCE_SIGNING/cadence-signing.p12" -k "$keychain" \
    -P "$(cat "$CADENCE_SIGNING/password")" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" \
    "$keychain" >/dev/null

# codesign looks for signing identities only in the keychains on this Mac's search list,
# whatever --keychain says. Without this step it reports "no identity found" for a
# certificate that is in this run's keychain. This run's keychain goes in front and
# clean_up puts the list back. scripts/check_update.sh found the same thing the hard way.
while IFS= read -r line; do known+=("$(xargs <<<"$line")"); done < <(security list-keychains -d user)
security list-keychains -d user -s "$keychain" "${known[@]}"
# Only for the log when a later step fails: what codesign can see, and by which names.
security find-identity "$keychain" >&2 || true

# Naming the certificate by its fingerprint rules out signing with another one.
fingerprint="$(/usr/bin/openssl x509 -in "$CADENCE_SIGNING/certificate.pem" \
    -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
[[ -n "$fingerprint" ]] || fail "the throwaway certificate has no fingerprint"

# --without-engine, because the speech engine is release.sh's business and this has to
# run on a server that has not built one.
scripts/build_app.sh --without-engine --version "$version" --output "$work/app" \
    --sign "$fingerprint" --keychain "$keychain"
app="$work/app/Cadence.app"
[[ -d "$app" ]] || fail "build_app.sh worked but made no app at $app"

# The same image release.sh builds, made the same way: the app, a shortcut to
# Applications for dragging it there, and the licence.
image="$work/release/Cadence-$version.dmg"
mkdir -p "$work/image" "$work/release"
mv "$app" "$work/image/"
ln -s /Applications "$work/image/Applications"
cp LICENSE "$work/image/Licence.txt"
hdiutil create -quiet -volname "Cadence" -srcfolder "$work/image" -format ULFO "$image"
[[ -s "$image" ]] || fail "hdiutil made no disk image at $image"

# Read only, and on a mount point of our own so that nothing appears in /Volumes and the
# path is known. Two of these on one build server would otherwise collide.
mkdir "$mountpoint"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mountpoint" "$image" ||
    fail "the disk image did not open"
attached=true

# Printed when something is missing, so that the log says what the image did contain.
list_image() { ls -lA "$mountpoint" >&2 || true; }

image_app="$mountpoint/Cadence.app"
[[ -d "$image_app" ]] || { list_image; fail "the disk image has no Cadence.app"; }
[[ -L "$mountpoint/Applications" ]] ||
    { list_image; fail "the disk image has no Applications link"; }
[[ "$(readlink "$mountpoint/Applications")" == /Applications ]] ||
    { list_image; fail "the Applications link does not point at /Applications"; }
[[ -f "$mountpoint/Licence.txt" ]] ||
    { list_image; fail "the disk image has no Licence.txt"; }
cmp -s LICENSE "$mountpoint/Licence.txt" ||
    { list_image; fail "Licence.txt is not the repository's LICENSE"; }

# What release.sh checks before publishing. The signature has to cover every file in the
# app, and it has to be this certificate's, not just any.
codesign --verify --strict --deep "$image_app" ||
    fail "the signature of the app in the image does not verify"
codesign --verify --strict --deep -R="certificate leaf = H\"$fingerprint\"" "$image_app" ||
    fail "the app in the image is not signed by the throwaway certificate $fingerprint"

# The designated requirement is how macOS decides that a later version is the same app.
# If it stops naming the certificate, every update would cost people their permissions.
# Both streams are taken, since the line arrives on one of them and the log is all a
# failure here has to be read from.
requirement="$(codesign -d -r- "$image_app" 2>&1 || true)"
[[ -n "$requirement" ]] || fail "the app in the image has no designated requirement"
lowercase_requirement="$(tr '[:upper:]' '[:lower:]' <<<"$requirement")"
lowercase_fingerprint="$(tr '[:upper:]' '[:lower:]' <<<"$fingerprint")"
[[ "$lowercase_requirement" == *"certificate "*"h\"$lowercase_fingerprint\""* ]] ||
    fail "the designated requirement does not name $lowercase_fingerprint, so an update would cost people their permissions. codesign printed: $requirement"

# The version has to come from --version and reach the plist inside the image.
reported="$(plutil -extract CFBundleShortVersionString raw \
    "$image_app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$reported" == "$version" ]] ||
    fail "the app in the image reports version '$reported', not $version"

# Taken down here as well as in the trap, because a volume that stays mounted has to
# fail the run rather than pass quietly.
hdiutil detach -quiet "$mountpoint" || fail "the disk image did not unmount"
attached=false
[[ -z "$(ls -A "$mountpoint")" ]] || fail "$mountpoint is still mounted"

echo "A release can be packaged, signed with a throwaway certificate ($fingerprint)"
echo "Checked: Cadence.app, the Applications link, Licence.txt, the signature, the"
echo "designated requirement, and version $version"
