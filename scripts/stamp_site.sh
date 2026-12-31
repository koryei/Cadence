#!/bin/bash
# Points the site at the newest published release: the download page, the one-line
# installer, and latest.json, which publish_manifest.sh also copies to GitHub for the
# app. Run by the workflows, so that nobody has to remember it.
# Changes the files in site/ and commits nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "error: $*" >&2; exit 1; }

# Pre-releases count too. Drafts do not.
read -r tag name digest < <(gh api "repos/koryei/Cadence/releases?per_page=20" --jq '
    [.[] | select(.draft | not)] | max_by(.published_at) |
    . as $release | .assets[] | select(.name | endswith(".dmg")) |
    "\($release.tag_name) \(.name) \(.digest)"')
version="${tag#v}"
checksum="${digest#sha256:}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "unexpected release name: $tag"
[[ "$name" == "Cadence-$version.dmg" ]] || fail "unexpected file in $tag: $name"
[[ "$checksum" =~ ^[0-9a-f]{64}$ ]] || fail "$tag has no checksum"
url="https://github.com/koryei/Cadence/releases/download/$tag/$name"

# Works with the sed of both Linux and macOS.
replace() { sed -E "$1" "$2" > "$2.new" && cat "$2.new" > "$2" && rm "$2.new"; }
replace "s/^version=\".*\"/version=\"$version\"/; s/^checksum=\".*\"/checksum=\"$checksum\"/" site/install.sh
replace "s#https://github.com/koryei/Cadence/releases/download/[^\"]*#$url#" site/download/index.html
grep -q "^version=\"$version\"$" site/install.sh && grep -q "^checksum=\"$checksum\"$" site/install.sh ||
    fail "the installer was not updated"
grep -q "href=\"$url\"" site/download/index.html || fail "the download page was not updated"
printf '{ "version": "%s", "url": "%s", "sha256": "%s" }\n' "$version" "$url" "$checksum" > site/latest.json

# Browsers keep each file for ten minutes. A new address for every publish stops them
# from combining an old stylesheet with a new page.
stamp="$(git rev-parse --short=12 HEAD)-$version"
for file in site/index.html site/page.js site/download/index.html site/download/download.js; do
    replace "s/\?v=dev/?v=$stamp/" "$file"
done
echo "The site offers Cadence $version"
