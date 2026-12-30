#!/bin/bash
# Fetches and builds everything the benchmark needs. Safe to rerun: finished
# steps are skipped. Nothing is installed outside this repository.
#
# Downloads run at low priority and one at a time, and the engine is built with
# two workers, so the Mac stays usable.
set -euo pipefail
cd "$(dirname "$0")/../.."

ENGINE_COMMIT=504c2b633eeab9fbd8d55aac74b3d63343b93179
ENGINE=vendor/whisper.blood
BLOOD=vendor/blood-0.0.22
LIBRISPEECH=vendor/librispeech
DOWNLOADS=vendor/downloads
RELEASE=https://github.com/anomalyco/blood/releases/download/v0.0.22
MODELS=https://huggingface.co/ggerganov/whisper.cpp/resolve/main

mkdir -p "$DOWNLOADS" models

# fetch URL FILE SHA256: downloads a file and refuses it if the contents differ.
fetch() {
  if [ -f "$2" ]; then return; fi
  echo "Downloading $(basename "$2")"
  nice -n 10 curl -fL --silent --show-error --retry 3 -o "$2.part" "$1"
  echo "$3  $2.part" | shasum -a 256 -c - >/dev/null
  mv "$2.part" "$2"
}

# The compiler for the engine's language, checked against its release's SHA256SUMS.txt.
if [ ! -x "$BLOOD/blood" ]; then
  fetch "$RELEASE/blood-0.0.22-macos-arm64.tar.gz" "$DOWNLOADS/blood-0.0.22-macos-arm64.tar.gz" \
    c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
  mkdir -p "$BLOOD"
  nice -n 10 tar -xzf "$DOWNLOADS/blood-0.0.22-macos-arm64.tar.gz" -C "$BLOOD"
fi

if [ ! -d "$ENGINE/.git" ]; then
  nice -n 10 git clone --quiet https://github.com/Heman10x-NGU/whisper.blood "$ENGINE"
  git -C "$ENGINE" checkout --quiet "$ENGINE_COMMIT"
fi
if [ "$(git -C "$ENGINE" rev-parse HEAD)" != "$ENGINE_COMMIT" ]; then
  echo "$ENGINE is not at the fixed commit $ENGINE_COMMIT" >&2
  exit 1
fi
if [ ! -x "$ENGINE/whisper_blood" ]; then
  # Keep the compiler's cache inside vendor/ and stop it leaving a helper running.
  (cd "$ENGINE" && BLOOD_DAEMON=0 BLOOD_JOBS=2 BLOOD_CACHE_DIR="$PWD/../blood-cache" \
    nice -n 10 ../blood-0.0.22/blood build wb.main --release -o whisper_blood)
fi

fetch "$MODELS/ggml-base.en.bin" models/ggml-base.en.bin \
  a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002
fetch "$MODELS/ggml-small.en.bin" models/ggml-small.en.bin \
  c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d

if [ ! -d "$LIBRISPEECH/LibriSpeech/test-clean" ]; then
  fetch https://www.openslr.org/resources/12/test-clean.tar.gz "$DOWNLOADS/test-clean.tar.gz" \
    39fde525e59672dc6d1551919b1478f724438a95aa55f874b576be21967e6c23
  mkdir -p "$LIBRISPEECH"
  nice -n 10 tar -xzf "$DOWNLOADS/test-clean.tar.gz" -C "$LIBRISPEECH"
fi
nice -n 10 /usr/bin/python3 -I bench/scripts/prepare_clips.py build \
  "$LIBRISPEECH/LibriSpeech/test-clean" bench/clips/manifest.json vendor/bench-clips
