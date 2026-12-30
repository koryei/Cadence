#!/bin/bash
# Measures a real dictation app on the same clips Cadence is measured on. It
# plays each clip into BlackHole, presses the app's hotkey, reads the text back
# and records how long it took and what it said. See bench/README.md.
#
# Examples:
#   bench/rival.sh --config bench/rivals.json --clips vendor/rival-clips --plan
#   bench/rival.sh --config bench/rivals.json --clips vendor/rival-clips --app cadence
#
# Everything after this line goes to RivalBench unchanged. It needs a Mac, an
# Accessibility grant for the program you start it from, and BlackHole 2ch.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "RivalBench needs a Mac: it presses another app's hotkey and reads its text field." >&2
  exit 1
fi

nice -n 10 swift build --package-path bench -c release --product RivalBench --jobs 2
exec bench/.build/release/RivalBench "$@"
