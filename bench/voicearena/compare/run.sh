#!/bin/bash
# Runs every model over the Voice Arena clips and the 252 held-out LibriSpeech
# clips, then prints both tables. Run setup.sh first.
#
# One job at a time, at the lowest priority, with at most 8 threads, so that a
# shared machine stays usable. CORES picks the processors, such as CORES=0-9.
# A run that is stopped carries on where it left off.
set -euo pipefail
cd "$(dirname "$0")/../../.."

export OMP_NUM_THREADS=8 OMP_WAIT_POLICY=PASSIVE
CORES=${CORES:-0-7}
D=bench/voicearena/compare
W=vendor/model-cmp
M=$W/models
PY=$W/venv/bin/python
MOONSHINE=$(echo $M/moon-cache/download.moonshine.ai/model/medium-streaming-en/quantized_*)

low() { taskset -c "$CORES" nice -n 19 "$@"; }

# The clips of one set: va (Voice Arena) or ls (LibriSpeech held-out).
clips() {
  if [ "$1" = va ]; then
    echo "--manifest vendor/voicearena/manifest.json --clips vendor/voicearena/clips"
  else
    echo "--manifest bench/clips/accuracy.json --clips vendor/accuracy-lab/clips/clean --split held-out"
  fi
}

cpp() { # SET NAME TOOL MODEL
  [ -f $W/runs/$1/$2.jsonl ] || low $PY -I -B $D/run_cpp.py $(clips $1) \
    --out $W/runs/$1/$2.jsonl --binary $W/build/bin/$3 --model $M/$4
}

onnx() { # SET NAME OPTIONS...
  local set=$1 name=$2
  shift 2
  [ -f $W/runs/$set/$name.jsonl ] || low $PY -I -B $D/run_onnx.py $(clips $set) \
    --out $W/runs/$set/$name.jsonl --threads 8 "$@"
}

moonshine() { # SET
  [ -f $W/runs/$1/moonshine-medium.jsonl ] || low $W/venv-moon/bin/python -I -B $D/run_onnx.py $(clips $1) \
    --out $W/runs/$1/moonshine-medium.jsonl --runtime moonshine --model-dir $MOONSHINE
}

main_models() { # SET
  cpp $1 cpp-base.en whisper-cli ggml-base.en.bin
  cpp $1 cpp-small.en whisper-cli ggml-small.en.bin
  cpp $1 cpp-distil-small.en whisper-cli ggml-distil-small.en.bin
  cpp $1 pk2-ggml-q8 parakeet-cli pk2-ggml/parakeet-v2-q8_0.bin
  onnx $1 pk2-onnx-int8 --runtime onnx-asr --model-dir $M/pk2-onnx --int8
  onnx $1 pku-onnx-int8 --runtime sherpa --model-dir $M/pku-int8
  moonshine $1
}

# The baseline: the accuracy lab's port of the engine's own rules.
low $PY -I -B bench/voicearena/transcribe.py --model $M/ggml-base.en.bin --name port-base.en --out $W/runs/va --workers 6
low $PY -I -B bench/voicearena/transcribe.py --model $M/ggml-small.en.bin --name port-small.en --out $W/runs/va --workers 6

main_models va
cpp va pk2-ggml-f16 parakeet-cli pk2-ggml/ggml-model.bin
onnx va pk2-onnx-fp32 --runtime onnx-asr --model-dir $M/pk2-onnx
onnx va pku-onnx-fp32 --runtime sherpa --model-dir $M/pku-fp
for model in base.en-q8_0 base.en-q5_1 small.en-q8_0 small.en-q5_1 distil-small.en-q8_0; do
  cpp va cpp-$model whisper-cli ggml-$model.bin
done
cpp va pk2-ggml-q5 parakeet-cli pk2-ggml/parakeet-v2-q5_0.bin

main_models ls
# lab.py keeps its clips and results under LAB_DIR and has no thread option to set.
for model in base.en small.en; do
  low $PY -B -c 'import runpy, sys; sys.path.insert(0, "bench/accuracy-lab")
runpy.run_path("bench/accuracy-lab/lab.py", run_name="__main__")' \
    run port-$model --split held-out --sets clean --model $M/ggml-$model.bin
done

# The largest model last: it takes the longest by far.
cpp va cpp-turbo-q5_0 whisper-cli ggml-large-v3-turbo-q5_0.bin
cpp ls cpp-turbo-q5_0 whisper-cli ggml-large-v3-turbo-q5_0.bin
cpp va cpp-turbo-q8_0 whisper-cli ggml-large-v3-turbo-q8_0.bin
cpp va cpp-turbo-f16 whisper-cli ggml-large-v3-turbo.bin

for set in va ls; do
  name=$([ $set = va ] && echo voicearena || echo librispeech)
  baseline=$([ $set = va ] && echo port-base.en || echo cpp-base.en)
  $PY -I -B $D/compare.py --set $name $(clips $set) --baseline $baseline $W/runs/$set/*.jsonl
done
