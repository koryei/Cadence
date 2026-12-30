#!/bin/bash
# Fetches the speech model and the speech the accuracy lab reads, then builds the
# clips and checks them against the lists. Safe to run again: finished steps are
# skipped. Nothing is installed outside this repository.
#
# Pass extra options straight to build_clips.py, such as
#   bench/accuracy-lab/setup.sh --sets clean,noise10 --noise vendor/demand/PCAFETER/ch01.wav
# The noise and quiet sets need bench/scripts/setup_perf.sh to have fetched the
# DEMAND recording first.
set -euo pipefail
cd "$(dirname "$0")/../.."

LAB=vendor/accuracy-lab
. bench/scripts/fetch.sh

fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin models/ggml-base.en.bin \
  a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002
fetch_librispeech test-clean 39fde525e59672dc6d1551919b1478f724438a95aa55f874b576be21967e6c23
fetch_librispeech test-other d09c181bba5cf717b3dee7d4d592af11a3ee3a09e08ae025c5506f6ebe961c29

mkdir -p "$LAB/models"
ln -sfn "$PWD/models/ggml-base.en.bin" "$LAB/models/ggml-base.en.bin"
nice -n 10 /usr/bin/python3 -I bench/accuracy-lab/build_clips.py \
  --librispeech vendor/librispeech/LibriSpeech --manifests bench/clips --out "$LAB" "$@"
