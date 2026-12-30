#!/bin/bash
# Installs Cadence, or replaces it with the version named below:
#
#   curl -fsSL https://koryei.github.io/Cadence/install.sh | bash
#
# What it does: downloads the disk image from the GitHub release, checks that it is
# exactly the published file and signed by Cadence's certificate, copies the app to
# Applications and opens it. It never asks for a password and changes nothing else.
#
# Cadence is not registered with Apple. macOS asks for approval only for apps that a
# browser downloaded, so it does not ask here. The two checks below stand in for it.
#
#   CADENCE_FOLDER   install somewhere other than /Applications
#   CADENCE_NO_OPEN  set to 1 to leave the app closed afterwards
set -euo pipefail

version="1.0.0"
checksum="a24747663195633a2db73255e42667287db966b7d2425ccc39be60256b5dbbdb"
identifier="io.github.koryei.cadence"
# The fingerprint of the certificate that signs every release.
certificate="17f04d0f438339e7712e7b3854ba0485831c010c"

say() { printf '%s\n' "$*"; }
fail() { printf 'Cadence was not installed: %s\n' "$*" >&2; exit 1; }

# Everything runs from here, called on the last line. If the connection drops while
# this script is still arriving, bash finds an unfinished function and runs nothing.
main() {
    [[ "$(uname -s)" == Darwin ]] || fail "it only runs on a Mac."
    # Asks the hardware, because a Terminal running under Rosetta reports Intel.
    [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]] ||
        fail "it needs a Mac with Apple silicon (M1 or later)."
    local macos
    macos="$(sw_vers -productVersion)"
    ((${macos%%.*} >= 15)) || fail "it needs macOS 15 or later. This Mac has $macos."

    local folder="${CADENCE_FOLDER:-/Applications}"
    [[ -d "$folder" && -w "$folder" ]] ||
        fail "you cannot add apps to $folder. Ask someone who manages this Mac."
    local target="$folder/Cadence.app"

    # Not local: the cleanup below runs after this function has ended.
    work="$(mktemp -d)"
    staged=""
    trap clean_up EXIT

    say "Downloading Cadence $version"
    local image="$work/Cadence.dmg"
    curl --fail --location --progress-bar --proto '=https' --proto-redir '=https' \
        --retry 2 --output "$image" \
        "https://github.com/koryei/Cadence/releases/download/v$version/Cadence-$version.dmg" ||
        fail "the download did not finish. Check your connection and run the command again."

    say "Checking the download"
    [[ "$(shasum -a 256 "$image" | cut -d' ' -f1)" == "$checksum" ]] ||
        fail "the download is not the published file. Run the command again."
    mkdir "$work/image"
    hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/image" "$image" ||
        fail "the disk image did not open."
    local rule="identifier \"$identifier\" and certificate leaf = H\"$certificate\""
    codesign --verify --strict --deep -R="$rule" "$work/image/Cadence.app" ||
        fail "the app is not signed by Cadence's certificate."

    # Copied next to its final place first, so a full disk cannot leave half an app.
    staged="$(mktemp -d "$folder/.cadence-install.XXXXXX")"
    ditto "$work/image/Cadence.app" "$staged/Cadence.app" ||
        fail "copying it to $folder did not work. Check that this Mac has free space."

    if [[ -e "$target" ]]; then
        quit_cadence
        say "Replacing the copy in $folder"
        mv "$target" "$staged/previous.app"
    fi
    if ! mv "$staged/Cadence.app" "$target"; then
        [[ ! -e "$staged/previous.app" ]] || mv "$staged/previous.app" "$target"
        fail "it could not be moved to $folder."
    fi

    say "Cadence $version is in $folder"
    if [[ "${CADENCE_NO_OPEN:-}" != 1 ]]; then
        open "$target"
        say "Follow the setup window. Then hold Right Option, speak and let go."
    fi
}

# Lets a dictation in progress finish saving. Never forces the app to stop.
quit_cadence() {
    pgrep -x Cadence >/dev/null || return 0
    say "Closing Cadence"
    osascript -e "tell application id \"$identifier\" to quit" >/dev/null 2>&1 || true
    local _
    for _ in $(seq 40); do
        pgrep -x Cadence >/dev/null || return 0
        sleep 0.25
    done
    fail "it is still running. Quit it from the menu bar and run the command again."
}

clean_up() {
    hdiutil detach -quiet "$work/image" 2>/dev/null || true
    # If the last step was interrupted, the previous copy goes back.
    if [[ -n "$staged" && -e "$staged/previous.app" && ! -e "$staged/../Cadence.app" ]]; then
        mv "$staged/previous.app" "$staged/../Cadence.app"
    fi
    rm -rf "$work" ${staged:+"$staged"}
}

main
