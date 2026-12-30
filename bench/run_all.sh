#!/bin/bash
# Reruns the whole benchmark: downloads, builds, tests, then measures.
# Extra options go to the benchmark, for example a second engine to compare:
#   bench/run_all.sh --engine new=/path/to/another/whisper_blood
set -euo pipefail
cd "$(dirname "$0")/.."

bench/scripts/setup.sh
nice -n 10 swift build --package-path bench -c release --jobs 2
nice -n 10 swift test --package-path bench --jobs 2

# Measurements run at normal priority, unlike the builds above.
bench/.build/release/LatencyBench \
  --engine baseline=vendor/whisper.blood/whisper_blood \
  --model base.en=models/ggml-base.en.bin \
  --model small.en=models/ggml-small.en.bin \
  --manifest bench/clips/manifest.json \
  --clips vendor/bench-clips \
  --output "bench/results/$(date -u +%Y-%m-%dT%H%M%SZ)" \
  "$@"
