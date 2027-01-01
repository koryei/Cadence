# Teaching the speech model to leave out what people take back

**This is a pilot.** It asks one question: can `small.en` learn to drop false starts, "um"
and corrections ("Tuesday, no wait, Wednesday") and to write spoken numbers as figures,
without ever writing a word nobody said? Nothing here is in the app. What it found is in
[finetune-pilot-2026-12-31.md](../results/finetune-pilot-2026-12-31.md).

The result is one ordinary model file. There is no second model, and nothing runs later than
today: the speech model simply writes the shorter text itself.

## The rule that stops it

Cadence may leave words out. It may never add or swap one. [`unsaid.py`](unsaid.py) counts
the written words that have no spoken word to stand for them. "Nineteen oh five" may become
1905, but "fifteen" may not become 50.

[`gate.py`](gate.py) compares every checkpoint with the untouched `small.en` on people the
model was not trained on. `small.en` mishears too, so the promise is **"no worse than
`small.en`"**, not "never". What is judged is the exported 8-bit file itself.

Some rules are about totals: no more unsaid words than before, none over silence, and no
clear rise of unsaid or lost words in any source. Totals have a weakness: a model that
mishears less could hide a new bad habit behind the gain. So three rules count clips, and
nothing can make up for them. Training stops if, in any source,

- words are invented, where nothing was said at all, in more clips than are cured of it;
- a stretch of three or more words that should have stayed is gone in over 2% of the clips;
- one unsaid word newly turns up in over 3% of the clips.

Among checkpoints that pass, the one with the fewest added and lost words is kept. The word
error rate only decides between equals.

Before training starts, faults are planted in the starting model's own transcripts: one added
word, one swapped word, a model that hears perfectly but adds a word to every clip, and one
that drops the last sentence. If the gate misses any of them, nothing is trained. As a test
of the whole path, `train.py --plant` trains a model to add a word. The gate must stop it.

**What the gate cannot see:** leaving out the wrong half of a correction. "Tuesday, no wait,
Wednesday" written as "Tuesday" holds only spoken words. The word error rate against the
meant text, reported beside it, does see that.

## The data

| Source | What it teaches | Licence |
|---|---|---|
| [AMI meetings](https://groups.inf.ed.ac.uk/ami/corpus/) | Real people stumbling. In 40 meetings, annotators marked hesitations, stutters and replaced words | CC BY 4.0 |
| [LibriTTS-R](https://huggingface.co/datasets/mythicinfinity/libritts_r) | To leave normal speech alone. About half of the sound | CC BY 4.0 |
| Our own dictations, from [`scripts.py`](scripts.py) and from pairs that an AI model wrote for Cadence and `build_data.py pairs` checked, read by [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) | Corrections, numbers, and sentences where "sorry" or "actually" must stay | Ours; the voices are Apache 2.0 |

From AMI we leave out replaced words, stutters, "um" and its relatives, and "you know", "I
mean" and "like" where they are marked as fillers. "So", "well" and "sort of" stay, because
they carry meaning. Stretches with larger numbers are not used from AMI and LibriTTS-R, since
both spell them out.

AMI and LibriTTS-R must be credited wherever the weights go. `CREDITS.txt` is written beside
every exported model for that.

**The 151 Voice Arena clips are the exam.** Their licence is CC BY-NC 4.0, so nothing we ship
may be made from them. They are never used for training, for
validation or to choose a checkpoint, and are never sent to the rented computer.
`build_data.py check` stops if any eight words in a row from them are in our data. The
person who wrote the scripts had seen the results on those clips, so the kinds of mistakes
practised here are not a blind choice.

## Run it

Everything but the training is free and runs on an ordinary computer. It needs
Python with `numpy scipy soundfile pyarrow kokoro-onnx`, and `torch` for training.

```sh
python bench/finetune/build_data.py ami
python bench/finetune/build_data.py libritts --hours 11
python bench/finetune/build_data.py synthetic --voice-models FOLDER
python bench/finetune/build_data.py synthetic --voice-models FOLDER --first 600 --count 1700
python bench/finetune/build_data.py pairs --voice-models FOLDER --pairs FOLDER --count 1600
python bench/finetune/build_data.py check
```

`vendor/finetune` must hold AMI's `ami/manual.zip` (manual annotations 1.6.2) and
`ami/audio/*.Headset-*.wav`, and LibriTTS-R's `libritts/*.parquet`.

[`modal_app.py`](modal_app.py) lists the commands for the rented GPU and how its cost is
limited: at most $15 for everything, about $1.37 an hour.

## The result file

[`ggml_file.py`](ggml_file.py) writes the trained weights into the shape of the official
`ggml-small.en-q8_0.bin`: 8 bits a weight, the same tensors in the same order. Quantising the
untouched model with it gives back the official file, byte for byte. To load such a file,
the engine needs the 8-bit support in
[PR #79](https://github.com/koryei/Cadence/pull/79), which is still a draft. Without it, the
file can be expanded to 16 bits with `bench/scripts/unquantize.cpp`.

## Tests

```sh
python3 bench/finetune/test_unsaid.py
python3 bench/finetune/test_finetune.py    # some parts need numpy and torch
```
