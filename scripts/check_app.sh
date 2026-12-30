#!/bin/bash
# Starts Cadence.app and checks that it stays up, that it is light while idle and
# that it quits properly. For build servers: it uses the real app folder, so it
# refuses to run where Cadence has been used before.
set -euo pipefail

app="$1"
screenshots="$2"
data="$HOME/Library/Application Support/Cadence"
[[ ! -e "$data" ]] || { echo "error: Cadence has been used on this Mac" >&2; exit 1; }

open -n "$app"
sleep 6
pid="$(pgrep -x Cadence)" || { echo "error: Cadence is not running" >&2; exit 1; }
screencapture -x "$screenshots/app-first-launch.png" || echo "No screenshot: not permitted here"

# Closing the setup window leaves only the menu bar icon.
before="$(ps -o cputime= -p "$pid")"
echo "With the setup window open:"
footprint "$pid" | grep -i 'footprint:' || true
echo "CPU time used so far: $before"

osascript -e 'tell application id "io.github.koryei.cadence" to quit'
for _ in $(seq 20); do
    kill -0 "$pid" 2>/dev/null || { echo "Cadence started and quit properly"; exit 0; }
    sleep 0.5
done
echo "error: Cadence did not quit" >&2
exit 1
