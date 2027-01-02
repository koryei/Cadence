#!/bin/bash
# Starts Cadence.app and checks that it stays up, that it is light while idle and
# that it quits properly. For build servers: it uses the real app folder, so it
# refuses to run where Cadence has been used before.
#
#   scripts/check_app.sh APP SCREENSHOTS [--released]
#
# --released is for a published app, which can be older than this code. It leaves out
# the check for behaviour that the published version may not have yet.
set -euo pipefail

app="$1"
screenshots="$2"
released="${3:-}"
data="$HOME/Library/Application Support/Cadence"
[[ ! -e "$data" ]] || { echo "error: Cadence has been used on this Mac" >&2; exit 1; }

# Without any one of these, names from Contacts would silently never work.
if [[ "$released" != --released ]]; then
    /usr/libexec/PlistBuddy -c "Print :NSContactsUsageDescription" "$app/Contents/Info.plist" >/dev/null
    [[ "$(codesign -d --entitlements - --xml "$app" 2>/dev/null)" == *personal-information.addressbook* ]] ||
        { echo "error: the app is not signed for Contacts" >&2; exit 1; }
    [[ -s "$app/Contents/Resources/known-words.txt" ]] || { echo "error: the word list is missing" >&2; exit 1; }
fi

open -n "$app"
sleep 6
pid="$(pgrep -x Cadence)" || { echo "error: Cadence is not running" >&2; exit 1; }
# Cadence belongs in the Dock only while a window is open.
in_dock() { lsappinfo info -only ApplicationType "$pid" | grep -q Foreground; }
[[ "$released" == --released ]] || in_dock || { echo "error: not in the Dock with the setup window open" >&2; exit 1; }
screencapture -x "$screenshots/app-first-launch.png" || echo "No screenshot: not permitted here"

sips -s format png "$app/Contents/Resources/Cadence.icns" --out "$screenshots/icon.png" >/dev/null

echo "With the setup window open:"
footprint "$pid" | grep -i 'phys_footprint:'

# The menu, with the mode switch, for a person to look at.
if osascript -e 'tell application "System Events" to tell process "Cadence" to click menu bar item 1 of menu bar 2' >/dev/null; then
    sleep 1
    screencapture -x "$screenshots/app-menu.png" || true
    osascript -e 'tell application "System Events" to key code 53' >/dev/null || true
    sleep 1
fi

# Opens the other windows from the menu bar icon, as a person would.
for name in Settings History; do
    osascript >/dev/null <<TEXT || { echo "Not photographed: $name"; continue; }
        tell application "System Events" to tell process "Cadence"
            click menu bar item 1 of menu bar 2
            click menu item "${name}…" of menu 1 of menu bar item 1 of menu bar 2
        end tell
TEXT
    sleep 2
    screencapture -x "$screenshots/app-$name.png" || true
    osascript -e 'tell application "System Events" to tell process "Cadence" to click button 1 of window 1' >/dev/null || true
    sleep 1
done

# Without the window only the menu bar icon is left, which is how Cadence spends
# nearly all of its time. See goal 4 in GOALS.md.
if osascript -e 'tell application "System Events" to tell process "Cadence" to click button 1 of window 1' >/dev/null; then
    sleep 3
    ! in_dock || { echo "error: still in the Dock without a window" >&2; exit 1; }
    echo "Idle:"
    footprint "$pid" | grep -i 'phys_footprint:'
    echo "CPU time now and 10 seconds later:"
    ps -o cputime= -p "$pid"; sleep 10; ps -o cputime= -p "$pid"
else
    echo "Idle use not measured: this Mac does not let scripts close windows"
fi

osascript -e "tell application id \"$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")\" to quit"
for _ in $(seq 20); do
    kill -0 "$pid" 2>/dev/null || { echo "Cadence started and quit properly"; exit 0; }
    sleep 0.5
done
echo "error: Cadence did not quit" >&2
exit 1
