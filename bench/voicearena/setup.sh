#!/bin/bash
# Fetches the public Voice Arena test split into vendor/, which git ignores.
# Safe to run again: a file that is already there is left alone.
#
# The dataset is CC BY-NC-4.0: not for commercial use, and not to be
# redistributed. Never commit the file, the clips made from it, or any list that
# holds its reference texts. See README.md.
set -euo pipefail
cd "$(dirname "$0")/../.."

. bench/scripts/fetch.sh

# Downloaded from Hugging Face, and refused unless its contents match this hash.
fetch https://huggingface.co/datasets/VoiceArena/Dictation_Dataset/resolve/main/data/test-00000-of-00001.parquet \
  vendor/voicearena/test.parquet \
  0b13f09bc5f5a326df0a7b002159b627ddcba37af0f19bbc413934c3a0bbfe80

echo "The recordings are in vendor/voicearena/test.parquet, 151 clips, CC BY-NC-4.0."
echo "They stay out of the repository: the licence forbids redistributing them."
