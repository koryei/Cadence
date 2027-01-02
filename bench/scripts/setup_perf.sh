#!/bin/bash
# Fetches the speech, noise and model that PerfBench needs, and builds its
# clips. Safe to rerun: finished steps are skipped. Nothing is installed outside
# this repository.
set -euo pipefail
cd "$(dirname "$0")/../.."

CLIPS=vendor/perf-clips
NOISE=vendor/demand/PCAFETER/ch01.wav
. bench/scripts/fetch.sh

fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin models/ggml-base.en.bin \
  a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002

# The clips are ready if they were built from exactly these lists and rules.
stamp="$(cat bench/clips/speed.json bench/clips/accuracy.json bench/clips/paused.json bench/scripts/prepare_perf_clips.py | shasum -a 256)"
if [ "$(cat "$CLIPS/stamp" 2>/dev/null)" = "$stamp" ]; then exit 0; fi

fetch_librispeech test-clean 39fde525e59672dc6d1551919b1478f724438a95aa55f874b576be21967e6c23
fetch_librispeech test-other d09c181bba5cf717b3dee7d4d592af11a3ee3a09e08ae025c5506f6ebe961c29
if [ ! -f "$NOISE" ]; then
  # A cafeteria, from DEMAND by Joachim Thiemann and others, CC BY 4.0. One of
  # the 16 microphones is enough.
  fetch https://zenodo.org/api/records/1227121/files/PCAFETER_16k.zip/content "$DOWNLOADS/PCAFETER_16k.zip" \
    89be7194b83cd583c4b12f4bf7c19e9cf0e612b95312e9f4aedc968cd811bcd5
  mkdir -p vendor/demand
  unzip -q -o "$DOWNLOADS/PCAFETER_16k.zip" PCAFETER/ch01.wav -d vendor/demand
fi

echo "Building the clips"
nice -n 10 /usr/bin/python3 -I bench/scripts/prepare_perf_clips.py build \
  "$LIBRISPEECH/LibriSpeech" "$NOISE" bench/clips "$CLIPS"
echo "$stamp" > "$CLIPS/stamp"
