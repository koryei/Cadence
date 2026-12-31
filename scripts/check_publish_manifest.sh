#!/bin/bash
# Checks scripts/publish_manifest.sh against a repository made on the spot, because a
# mistake there would only show when installed apps stop hearing about new versions.
set -euo pipefail
fail() { echo "error: $*" >&2; exit 1; }
script="$(cd "$(dirname "$0")" && pwd)/publish_manifest.sh"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git init --quiet --bare "$work/github.git"
git init --quiet "$work/clone"
git -C "$work/clone" remote add origin "$work/github.git"
mkdir "$work/clone/scripts"
cp "$script" "$work/clone/scripts/"

publish() {
    echo "$1" > "$work/latest.json"
    "$work/clone/scripts/publish_manifest.sh" "$work/latest.json"
}
published() { git -C "$work/github.git" "$@" refs/heads/updates; }

publish one
publish one
[[ "$(published rev-list --count)" == 1 ]] || fail "the same manifest was published twice"
publish two
[[ "$(published rev-list --count)" == 2 ]] || fail "the new manifest was not added to the branch"
[[ "$(git -C "$work/github.git" show updates:latest.json)" == two ]] || fail "the wrong manifest is offered"
[[ "$(git -C "$work/github.git" ls-tree --name-only updates)" == latest.json ]] ||
    fail "the branch holds more than the manifest"

# If GitHub cannot be asked, it must not report success.
git -C "$work/clone" remote set-url origin "$work/gone.git"
if publish three 2>/dev/null; then fail "an unreachable repository was not noticed"; fi
echo "The manifest is published correctly"
