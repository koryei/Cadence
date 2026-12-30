#!/bin/bash
# Builds the program that hosts Cadence's code, from another checkout, so that
# PerfBench can compare two versions of the app's own code:
#
#   git worktree add ../cadence-b some-branch
#   bench/scripts/build_worker.sh ../cadence-b
#
# The last line it prints is the path to give to `--worker B=PATH`. The other
# checkout must contain the commit that added PerfBench.
set -euo pipefail
[ $# -eq 1 ] && [ -f "$1/Package.swift" ] || { echo "usage: build_worker.sh CHECKOUT" >&2; exit 1; }
source="$(cd "$1" && pwd)"
cd "$(dirname "$0")/../.."

# Its own build folder, so that the two versions never mix.
build="$PWD/bench/.build/worker-$(basename "$source")"
CADENCE_SOURCE="$source" nice -n 10 swift build --package-path bench -c release --jobs 2 \
  --product AppWorker --scratch-path "$build" >&2
echo "$(CADENCE_SOURCE="$source" swift build --package-path bench -c release --scratch-path "$build" --show-bin-path)/AppWorker"
