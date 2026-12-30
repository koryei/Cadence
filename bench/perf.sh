#!/bin/bash
# Prepares and runs PerfBench. The first argument is "quick" or "full"; all
# others go to PerfBench. Examples:
#   bench/perf.sh quick
#   bench/perf.sh full --engine A=build/engine/whisper_blood --engine B=/path/to/another
#
# With no --engine it uses the one that engine/build.sh makes, and with no
# --model it uses base.en.
set -euo pipefail
cd "$(dirname "$0")/.."

options=("$@")
if [[ " $* " != *" --engine "* ]]; then
  if [ ! -x build/engine/whisper_blood ]; then
    echo "The speech engine is not built yet. Run these two first:" >&2
    echo "  bench/scripts/setup.sh" >&2
    echo "  engine/build.sh --blood vendor/blood-0.0.22/blood" >&2
    exit 1
  fi
  options+=(--engine build/engine/whisper_blood)
fi
[[ " $* " == *" --model "* ]] || options+=(--model models/ggml-base.en.bin)

bench/scripts/setup_perf.sh
nice -n 10 swift build --package-path bench -c release --jobs 2
exec bench/.build/release/PerfBench "${options[@]}"
