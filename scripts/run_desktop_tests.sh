#!/bin/bash
# Runs the tests that use real apps, after `swift test -c release` has built them.
# For build servers: they open apps, type into them and use the clipboard.
#
# If they get stuck, this shows where and stops them.
set -euo pipefail

screenshots="$1"
CADENCE_DESKTOP_TESTS=1 swift test -c release --skip-build --filter DesktopTests &
tests=$!

for _ in $(seq 150); do
    sleep 1
    if ! kill -0 "$tests" 2>/dev/null; then
        wait "$tests"
        exit
    fi
done

echo "error: the desktop tests are stuck" >&2
screencapture -x "$screenshots/desktop-tests-stuck.png" || true
stuck="$(pgrep -f 'swiftpm-testing-helper' | tail -1 || true)"
[[ -z "$stuck" ]] || sample "$stuck" 1 -mayDie | head -150 || true
pkill -P "$tests" || true
kill "$tests" || true
exit 1
