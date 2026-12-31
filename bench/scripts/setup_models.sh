#!/bin/bash
# Fetches the stronger speech models to compare with base.en, about 940 MB. Safe to rerun:
# finished steps are skipped. Needs Apple's command line tools for the expander.
#
# The two quantized models are also expanded to 16 bits, because the engine cannot read the
# 5-bit one. Expanded models show the accuracy of quantizing, but not its speed or memory.
# See bench/README.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
MODELS=https://huggingface.co/ggerganov/whisper.cpp/resolve/main
. bench/scripts/fetch.sh

fetch "$MODELS/ggml-small.en.bin" models/ggml-small.en.bin \
  c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d
fetch "$MODELS/ggml-small.en-q5_1.bin" models/ggml-small.en-q5_1.bin \
  bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30
fetch "$MODELS/ggml-small.en-q8_0.bin" models/ggml-small.en-q8_0.bin \
  67a179f608ea6114bd3fdb9060e762b588a3fb3bd00c4387971be4d177958067

mkdir -p build
c++ -std=c++17 -O2 -o build/unquantize bench/scripts/unquantize.cpp
for kind in q5_1 q8_0; do
  expanded="models/ggml-small.en-$kind-as-fp16.bin"
  [ -f "$expanded" ] || build/unquantize "models/ggml-small.en-$kind.bin" "$expanded"
done
