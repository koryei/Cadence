#!/bin/bash
# Turns the Voice Arena clips into WAV files, transcribes them, and writes the report.
#
#   bench/voicearena/setup.sh                     # once: fetch the data
#   bench/voicearena/run.sh [NAME]                # extract, transcribe, report
#
# PYTHON is the interpreter to use, and it needs pyarrow, numpy and torch. Any
# CPU-only torch will do: there is no graphics card in this path.
set -euo pipefail
cd "$(dirname "$0")/../.."

PYTHON=${PYTHON:-python3}
name=${1:-base.en}

"$PYTHON" bench/voicearena/extract.py
"$PYTHON" bench/voicearena/transcribe.py --name "$name" "${@:2}"
"$PYTHON" bench/voicearena/report.py --name "$name"
