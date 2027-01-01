#!/bin/bash
# Builds the speech engine from its fixed source and checks that it really transcribes.
# This is what CI runs, so an engine change can be checked without anyone's own Mac.
#
#   scripts/check_engine.sh DOWNLOADS [turbo]
#
# DOWNLOADS is a folder for the compiler, a speech model and a recording, about 210 MB.
# With "turbo", the engine is checked with large-v3-turbo instead, which is another 870 MB.
# Keep it outside this repository. Running again reuses what is there. Nothing is installed.
#
# Needs a Mac with Apple silicon and Apple's command line tools. It says nothing about
# speed: that has to be measured on a real Mac, never a virtual one.
set -euo pipefail

[[ $# -eq 1 || ( $# -eq 2 && "$2" == turbo ) ]] || { echo "usage: scripts/check_engine.sh DOWNLOADS [turbo]" >&2; exit 2; }
check="${2:-small}"
mkdir -p "$1"
downloads="$(cd "$1" && pwd)"
cd "$(dirname "$0")/.."

# fetch URL FILE SHA256: downloads a file unless it is there, and always checks its contents.
fetch() {
    if [[ ! -f "$2" ]]; then
        echo "Downloading $(basename "$2")"
        curl -fL --silent --show-error --retry 3 -o "$2.part" "$1"
        mv "$2.part" "$2"
    fi
    echo "$3  $2" | shasum -a 256 -c - || { echo "error: $2 is not the expected file. Delete it and run this again" >&2; exit 1; }
}

fetch https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-macos-arm64.tar.gz \
    "$downloads/blood.tar.gz" c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
if [[ "$check" == turbo ]]; then
    model="$downloads/ggml-large-v3-turbo-q8_0.bin"
    fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q8_0.bin \
        "$model" 317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1
else
    # The smallest model the engine accepts. Cadence itself uses base.en, which is twice the size.
    model="$downloads/ggml-tiny.en.bin"
    fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-tiny.en.bin \
        "$model" 921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f
fi
# Eleven seconds of President Kennedy's inaugural address, which is in the public domain.
fetch https://raw.githubusercontent.com/ggml-org/whisper.cpp/96ec4d9823e9d0211944172da35f9f29134af990/samples/jfk.wav \
    "$downloads/jfk.wav" 59dfb9a4acb36fe2a2affc14bacbee2920ff435cb13cc314a08c13f66ba7860e

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/blood"
tar -xzf "$downloads/blood.tar.gz" -C "$work/blood"

engine/build.sh --blood "$work/blood/blood"
engine=build/engine/whisper_blood

# Compiles every GPU program and tries the GPU, so an unsuitable one is named here.
"$engine" selfcheck

if [[ "$check" == turbo ]]; then
    python3 engine/test_turbo.py "$engine" "$model" "$downloads/jfk.wav"
    exit
fi

# The session test compares the engine with itself, so an engine that is always wrong in
# the same way would pass it. This compares it with what was really said.
text="$("$engine" transcribe "$model" "$downloads/jfk.wav")"
echo "Heard: $text"
[[ "$text" == *"what your country can do for you"* ]] || { echo "error: those are not the words in the recording" >&2; exit 1; }

# The session test needs two recordings with different words. The second is the first
# three seconds of the same speech: "And so, my fellow Americans".
python3 - "$downloads/jfk.wav" "$work/opening.wav" <<'PY'
import sys
import wave

with wave.open(sys.argv[1]) as speech, wave.open(sys.argv[2], "wb") as opening:
    opening.setparams(speech.getparams())
    opening.writeframes(speech.readframes(3 * speech.getframerate()))
PY
python3 engine/test_session.py "$engine" "$model" "$downloads/jfk.wav" "$work/opening.wav"
