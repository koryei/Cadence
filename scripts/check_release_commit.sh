#!/bin/bash
# Refuses a release built from a commit that already carries one.
#
# GitHub Pages gives every deploy a version taken from the commit its workflow ran
# for. Two releases from one commit therefore share a version, and the second
# deploy is accepted but changes nothing: the site keeps offering the older
# release while the deploy step reports success. That happened to 1.0.4, and the
# only visible sign was a download that stayed one version behind.
#
# Run by the site workflow before it publishes anything. Run it by hand with the
# commit you are about to release: scripts/check_release_commit.sh <commit>
set -euo pipefail
fail() { echo "error: $*" >&2; exit 1; }

commit="${1:?usage: check_release_commit.sh <commit>}"
repo="${GITHUB_REPOSITORY:?not running in a workflow}"

[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "unexpected commit: $commit"

# Our release tags are lightweight, so a tag names the commit directly. An
# annotated tag would carry its own object instead, and would not be seen here.
same=()
while read -r ref sha; do
    [[ "$sha" == "$commit" ]] && same+=("${ref#refs/tags/}")
done < <(gh api "repos/$repo/git/refs/tags?per_page=100" --jq '.[] | "\(.ref) \(.object.sha)"')

if (( ${#same[@]} )); then
    fail "commit ${commit:0:9} already carries ${same[*]}. GitHub Pages deploys once per commit, so this release would not reach the site and the download would keep the older version. Either release from a newer commit, or run the site workflow by hand from one: gh workflow run site.yml --ref main"
fi

echo "commit ${commit:0:9} carries no other release, so the site can change for this one"
