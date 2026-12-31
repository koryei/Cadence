#!/bin/bash
# Puts site/latest.json, as written by stamp_site.sh, on the `updates` branch, which is
# where the app looks for new versions. The branch holds that one file and shares no
# history with the code. Creates the branch the first time.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "error: $*" >&2; exit 1; }

file="${1:-site/latest.json}"
[[ -s "$file" ]] || fail "$file is missing. Run scripts/stamp_site.sh first"
branch="refs/heads/updates"

export GIT_AUTHOR_NAME="github-actions[bot]"
export GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

blob="$(git hash-object -w "$file")"
tree="$(printf '100644 blob %s\tlatest.json\n' "$blob" | git mktree)"

# Stops here if GitHub cannot be asked, and prints nothing if there is no branch yet.
existing="$(git ls-remote origin "$branch")"
parent=()
if [[ -n "$existing" ]]; then
    git fetch --quiet --depth=1 origin "$branch"
    if [[ "$(git rev-parse 'FETCH_HEAD^{tree}')" == "$tree" ]]; then
        echo "The manifest is already up to date"
        exit 0
    fi
    parent=(-p "$(git rev-parse FETCH_HEAD)")
fi

commit="$(git commit-tree "$tree" ${parent[@]+"${parent[@]}"} -m "chore: update the release manifest")"
# Never forced: if someone else wrote the branch meanwhile, this fails and says so.
git push --quiet origin "$commit:$branch"
echo "Published the manifest"
