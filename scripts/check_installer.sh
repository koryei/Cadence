#!/bin/bash
# Checks site/install.sh the way people run it: a first install, a repeat over the
# existing app, and a download that is not the published file. For build servers: it
# puts Cadence in Applications, so it refuses to run where Cadence is installed.
set -euo pipefail

app="/Applications/Cadence.app"
script="$(cd "$(dirname "$0")/.." && pwd)/site/install.sh"
export CADENCE_NO_OPEN=1
fail() { echo "error: $*" >&2; exit 1; }

[[ ! -e "$app" ]] || fail "Cadence is already installed on this Mac"

bash < "$script"
codesign --verify --strict --deep "$app"

# A mark inside the old copy shows whether it was really replaced.
touch "$app/old-copy"
bash < "$script"
[[ ! -e "$app/old-copy" ]] || fail "the old copy was not replaced"

# With another expected checksum the real file must be refused, and the app kept.
if sed 's/^checksum=.*/checksum="0000"/' "$script" | bash; then
    fail "a file with the wrong checksum was installed"
fi
codesign --verify --strict --deep "$app"

# The same for an app signed by someone else.
if sed "s/^certificate=.*/certificate=\"$(printf '0%.0s' {1..40})\"/" "$script" | bash; then
    fail "an app signed by another certificate was installed"
fi
codesign --verify --strict --deep "$app"

leftovers="$(find /Applications -maxdepth 1 -name '.cadence-install.*')"
[[ -z "$leftovers" ]] || fail "files were left behind: $leftovers"
echo "The installer works"
