#!/bin/bash
# Fetches what run.sh needs into vendor/model-cmp/, which git ignores: whisper.cpp,
# two Python environments and the models, about 10 GB. Safe to run again.
#
# Every model file is refused unless its contents match the hash of the one that
# was measured. Run bench/voicearena/setup.sh and bench/accuracy-lab/setup.sh
# first, for the clips.
set -euo pipefail
cd "$(dirname "$0")/../../.."

. bench/scripts/fetch.sh

W=vendor/model-cmp
M=$W/models
mkdir -p $M/pk2-onnx $M/pku-int8 $M/pku-fp $M/pk2-ggml

[ -d $W/venv ] || python3 -m venv $W/venv
nice -n 10 $W/venv/bin/pip install -q --index-url https://download.pytorch.org/whl/cpu torch==2.16.0
nice -n 10 $W/venv/bin/pip install -q numpy==2.6.0 pyarrow==27.0.0 pyyaml==6.0.5 onnxruntime==1.32.0 \
  onnx-asr==0.13.0 sherpa-onnx==2.0.4
# Moonshine brings its own copy of ONNX Runtime, so it gets its own environment.
[ -d $W/venv-moon ] || python3 -m venv $W/venv-moon
nice -n 10 $W/venv-moon/bin/pip install -q numpy==2.6.0 moonshine-voice==0.1.6
$W/venv-moon/bin/python -I -c '
from pathlib import Path
from moonshine_voice.download import get_model_for_language
from moonshine_voice.moonshine_api import ModelArch
get_model_for_language("en", ModelArch.MEDIUM_STREAMING, cache_root=Path("vendor/model-cmp/models/moon-cache").resolve())'

# whisper.cpp v1.9.6, which also runs Parakeet.
if [ ! -d $W/whisper.cpp ]; then
  git clone -q --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp $W/whisper.cpp
fi
[ "$(git -C $W/whisper.cpp rev-parse HEAD)" = 96ec4d9823e9d0211944172da35f9f29134af990 ]
nice -n 10 cmake -S $W/whisper.cpp -B $W/build -DCMAKE_BUILD_TYPE=Release >/dev/null
nice -n 10 cmake --build $W/build -j 4 >$W/build.log

fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en.bin \
  $M/ggml-base.en.bin \
  a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en-q8_0.bin \
  $M/ggml-base.en-q8_0.bin \
  a4d4a0768075e13cfd7e19df3ae2dbc4a68d37d36a7dad45e8410c9a34f8c87e
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en-q5_1.bin \
  $M/ggml-base.en-q5_1.bin \
  4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small.en.bin \
  $M/ggml-small.en.bin \
  c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small.en-q8_0.bin \
  $M/ggml-small.en-q8_0.bin \
  67a179f608ea6114bd3fdb9060e762b588a3fb3bd00c4387971be4d177958067
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small.en-q5_1.bin \
  $M/ggml-small.en-q5_1.bin \
  bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin \
  $M/ggml-large-v3-turbo.bin \
  1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q8_0.bin \
  $M/ggml-large-v3-turbo-q8_0.bin \
  317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q5_0.bin \
  $M/ggml-large-v3-turbo-q5_0.bin \
  394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2
fetch https://huggingface.co/distil-whisper/distil-small.en/resolve/9e4a67ca4569c30be43a3fe7fba1621e504f0093/ggml-distil-small.en.bin \
  $M/ggml-distil-small.en.bin \
  7691eb11167ab7aaf6b3e05d8266f2fd9ad89c550e433f86ac266ebdee6c970a
fetch https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2/resolve/c00e38779b028d48624b08ab3d9909952db43901/parakeet-tdt-0.6b-v2.nemo \
  $M/parakeet-tdt-0.6b-v2.nemo \
  d99e39955c9d3d0350d8fb7c75e40c64a2b2eaeb003883d7c941fd2e8747b28c
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/encoder-model.onnx \
  $M/pk2-onnx/encoder-model.onnx \
  81107a685fe531b58219307cc59d10028d9253c65eade7aafac4f5c1827c86e9
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/encoder-model.onnx.data \
  $M/pk2-onnx/encoder-model.onnx.data \
  82da3f8696afb2aabf0502061d585caedb1ed66219d9d5953d5b24fa1ffeafe0
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/decoder_joint-model.onnx \
  $M/pk2-onnx/decoder_joint-model.onnx \
  4ded50ac400a360b8a31eee9ea1598799a42ca94475aa997fb58ae41cc502276
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/encoder-model.int8.onnx \
  $M/pk2-onnx/encoder-model.int8.onnx \
  4aa078000b297e76b2620d1d07becfb1fd612971845fd3e27fcca35e9114d89d
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/decoder_joint-model.int8.onnx \
  $M/pk2-onnx/decoder_joint-model.int8.onnx \
  097d6c656ab40d266b8030c369a4d836934cb7f3aaea7b8827a37784a1b6ee19
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/nemo128.onnx \
  $M/pk2-onnx/nemo128.onnx \
  52a876971ab68a567d3654ae5790234601146ca2808381204e00fdc5b99a3c07
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/vocab.txt \
  $M/pk2-onnx/vocab.txt \
  ec182b70dd42113aff6c5372c75cac58c952443eb22322f57bbd7f53977d497d
fetch https://huggingface.co/istupakov/parakeet-tdt-0.6b-v2-onnx/resolve/13288b36e8b7a7e90d46f10cae60d9c5ec7b1d45/config.json \
  $M/pk2-onnx/config.json \
  eaab520009b972fb278a2ecdadb80661031aac7d14cda8b23b6a89eefe1ddd1c
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming/resolve/8a99bd99ad2c56dae89215b4523bfa090521a173/encoder.int8.onnx \
  $M/pku-int8/encoder.int8.onnx \
  8bc29bba33af21aabbfb181a1e256bf70af9e0865294653b6beb2623bb711e4c
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming/resolve/8a99bd99ad2c56dae89215b4523bfa090521a173/encoder.int8.weights \
  $M/pku-int8/encoder.int8.weights \
  f1cf4caab697aaa20988a590f8c85f9ad9f45858f5f80a5715e1aed758198523
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming/resolve/8a99bd99ad2c56dae89215b4523bfa090521a173/decoder.int8.onnx \
  $M/pku-int8/decoder.int8.onnx \
  a5e223392c90e75f8144cdb5eb95af7625db389e39edef2bd1a9c872b3298fe6
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming/resolve/8a99bd99ad2c56dae89215b4523bfa090521a173/joiner.int8.onnx \
  $M/pku-int8/joiner.int8.onnx \
  869f43f7d24595c55581ad3bf249a935fb8a71389fbdaa7504b9f46f93140f8a
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming/resolve/8a99bd99ad2c56dae89215b4523bfa090521a173/tokens.txt \
  $M/pku-int8/tokens.txt \
  dc0b4584ab2e4ddbf888425c076c61b736e7356a015250db7d307e6f1a8188ff
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-non-streaming/resolve/e644d8f815ce94d33b4893ae9f8422ac369dac42/encoder.onnx \
  $M/pku-fp/encoder.onnx \
  3bd8c3b18824bc2ed1ec42a33d86959f26cfa99bf6a1164752977f07846bc87c
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-non-streaming/resolve/e644d8f815ce94d33b4893ae9f8422ac369dac42/encoder.weights \
  $M/pku-fp/encoder.weights \
  c728202dd635d5d31e74ec0088517ec53b7bd86f5454157be2e1dc5dad0d725f
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-non-streaming/resolve/e644d8f815ce94d33b4893ae9f8422ac369dac42/decoder.onnx \
  $M/pku-fp/decoder.onnx \
  fadf9652e23b7a25e76c0775cd1f83864914bd9ef534a9dcbd54854615a2bbda
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-non-streaming/resolve/e644d8f815ce94d33b4893ae9f8422ac369dac42/joiner.onnx \
  $M/pku-fp/joiner.onnx \
  25b22d9b6d6c4394508ea553f1aa851f7bef6ddc0d6019e16a914de8c1b5022d
fetch https://huggingface.co/csukuangfj2/sherpa-onnx-nemo-parakeet-unified-en-0.6b-non-streaming/resolve/e644d8f815ce94d33b4893ae9f8422ac369dac42/tokens.txt \
  $M/pku-fp/tokens.txt \
  dc0b4584ab2e4ddbf888425c076c61b736e7356a015250db7d307e6f1a8188ff

# Parakeet for whisper.cpp is converted here from NVIDIA's own file.
[ -f $M/pk2-ggml/ggml-model.bin ] || nice -n 10 $W/venv/bin/python -I -B \
  $W/whisper.cpp/models/convert-parakeet-to-ggml.py --model $M/parakeet-tdt-0.6b-v2.nemo --out-dir $M/pk2-ggml
for type in q8_0 q5_0; do
  [ -f $M/pk2-ggml/parakeet-v2-$type.bin ] ||
    nice -n 10 $W/build/bin/parakeet-quantize $M/pk2-ggml/ggml-model.bin $M/pk2-ggml/parakeet-v2-$type.bin $type
done
[ -f $M/ggml-distil-small.en-q8_0.bin ] ||
  nice -n 10 $W/build/bin/whisper-quantize $M/ggml-distil-small.en.bin $M/ggml-distil-small.en-q8_0.bin q8_0

echo "Ready. Run bench/voicearena/compare/run.sh"
