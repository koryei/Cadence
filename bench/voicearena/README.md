# Voice Arena Zero Edit Rate

Answers one question: **how much of Cadence's dictation comes out needing no edit
at all**, measured on the public Voice Arena Dictation Dataset. It exists to find
out what we are trying to beat, not to publish a rank.

- [The number this cannot be](#the-number-this-cannot-be-and-why)
- [What it runs](#what-it-runs)
- [The licence](#the-licence)
- [Run it](#run-it)
- [The three numbers](#the-three-numbers)
- [What is measured, and what is not](#what-is-measured-and-what-is-not)

## The number this cannot be, and why

The published Voice Arena leaderboard scores **Zero Edit Rate** as a 3-of-5
majority of five language-model judges answering "could this draft be sent as it
is?". The figure here is **exact string equality**. Ours is far stricter: a single
capital letter fails a clip. **The two are never comparable**, and no figure from
this folder may be set beside the 83.5% that Voice Arena reports for Wispr Flow as
though they measured the same thing.

The set differs as well. The leaderboard reports 761 recordings from 87 speakers;
this public test split holds 151 from 71. Neither the ruler nor the clips are the
same, so nothing here is a rival's score and nothing here is a rank.

## What it runs

Cadence's engine is `whisper.blood`: Blood 0.0.22 with Metal shaders, linked
against Apple's `Metal` and `Foundation` frameworks through an Objective-C bridge.
**It cannot be built or run on Linux**, so it cannot produce this number on a
Linux box. That was checked, not assumed:

```sh
$ engine/build.sh --blood /path/to/blood
error: building needs a Mac with Apple silicon. Use --check on other systems

$ blood build wb.main --release
error: native link failed for wb.main -> /tmp/wb-linux-probe
link …: could not start clang
hint: `clang` was not found. Blood requires Clang 16+ …

$ gcc -c src/metal_bridge.m
gcc: fatal error: cannot execute `cc1obj': No such file or directory

$ ls /usr/include/Metal /System/Library/Frameworks
ls: cannot access '/usr/include/Metal': No such file or directory
ls: cannot access '/System/Library/Frameworks': No such file or directory
```

The engine's rules still type-check here (`engine/build.sh --check` passes), and
upstream lists CUDA and Linux among the things it does not have.

So `transcribe.py` runs **`bench/accuracy-lab/whisper_ref.py`**: the accuracy
lab's port of the engine's own rules onto the CPU, reading the same
`ggml-base.en.bin` weights the app reads — the same sound preparation, the same
choice of each word piece, the same way a long recording moves from window to
window. That file's own README is blunt about it: *"It is not the engine. It is a
port of the engine's rules onto the CPU, using the same ggml file."*

**Every number this folder prints describes that port, on a CPU, not the app.**
The report says so at the top, every run records it in its `.meta.json`, and it is
the first thing to read before quoting anything.

## The licence

The dataset is **CC BY-NC-4.0**: not for commercial use, and not to be
redistributed. `setup.sh` fetches it into `vendor/`, which git ignores.

Nothing from it is committed: not the recordings, not the reference texts, and not
the list of clips that `extract.py` writes, because that list holds the
references. The one exception is the report, which quotes ten of the 151
references so that its worst cases can be checked; they are analysis, not a copy
of the set.

## Run it

```sh
bench/voicearena/setup.sh          # fetch the parquet, checksum checked
bench/voicearena/run.sh            # extract, transcribe, report
```

`setup.sh` downloads 101 MB (`shasum` must be installed, as for the other setup
scripts here). `run.sh` needs a Python with `pyarrow`, `numpy` and `torch`; any
CPU-only torch will do. Pick the interpreter with `PYTHON=`:

```sh
PYTHON=vendor/va-venv/bin/python bench/voicearena/run.sh
```

Each step also runs alone: `extract.py` writes the WAV files and the list of clips,
`transcribe.py` writes one line of text per clip, `report.py` scores them and
writes `bench/results/voicearena-<date>.md`. A run that is stopped and started
again skips the clips it already has.

The checks for the scoring run anywhere, without a model:

```sh
python3 bench/voicearena/test_score.py
```

## The three numbers

They answer different questions and are never added together.

| Number | What it is |
|---|---|
| **Exact Zero Edit Rate** | The text equals the reference character for character, once the whitespace around it is trimmed and a CRLF file is read as an LF one. A capital letter, a full stop or a paragraph break counts. The headline. |
| **Words-only word error rate** | Words wrong, missing or extra with capital letters, punctuation and whitespace ignored, under the project's own word rule (the one in `bench/accuracy-lab/scoring.py`, so the figure can be read beside our other accuracy numbers). It shows how much of the gap is misheard words. |
| **Formatting-only gap** | How many clips would match exactly if only the writing were fixed. **An estimate**, made by the rule below. Not a measurement of what an ideal formatter would produce, because this repository has no formatter. |

The estimate's rule, in full: both sides are lowercased; punctuation, hyphens and
paragraph breaks are dropped; and a number written as a numeral or in words is
read the same (`4,000`, `4000`, `four thousand`, `$4,000`), including decimals
(`4.3` / `four point three`), ordinals (`31st` / `thirty first`) and a number stuck
to a letter (`v2` / `v two`). Nothing else is forgiven. A date written `1/6` for
`January 6`, an address written `priya dot raman at` for `priya.raman@`, or a mark
that changes a sentence's meaning all still count as failures, so the figure is a
floor for what a real formatter could do — and it says nothing about whether such
a formatter can exist or what it would cost.

The report also counts exact matches the way `RivalScoring.swift` counts them,
which splits both sides on whitespace first and so cannot see a paragraph break.
That is the rule a `RivalBench` run on a Mac will use, so the two can be
reconciled; the difference is exactly the clips whose only fault is a line break
where a space belongs.

## What it found on 2026-12-30

The full report is
[bench/results/voicearena-2026-12-30.md](../results/voicearena-2026-12-30.md), and
everything below comes from it. All 151 clips, one Linux x86_64 box, CPU only,
`base.en`, greedy decoding, no audio lost.

| Number | Result |
|---|---:|
| Exact Zero Edit Rate | **7 of 151, 4.6%** |
| Words-only word error rate | **688 of 6,664 words, 10.3%** |
| Formatting-only gap | **21 clips, an estimated 18.5%** |

Counted with `RivalScoring.swift`'s whitespace-forgiving rule instead, the exact
figure is 13 of 151, 8.6%; those six extra clips differ only by a line break.

- **Misheard words are the problem, not the writing.** 118 of the 144 failed clips
  are wrong words, and only 31 clips (20.5%) had no word errors at all. A perfect
  formatter could therefore rescue at most a fifth of this set.
- **Formatting would take 4.6% to 18.5% at best**, under a rule that already
  forgives numbers, ordinals, decimals and casing. That is the size of the prize,
  and it is an estimate.
- **Paragraph breaks are a decision, not punctuation.** 20 clips differ only there,
  and 16 of them broke the text into *more* lines than the reference. Of the 50
  clips with a paragraph break in the reference, none came out exact, and 92 clips
  overall had more line breaks than the reference.
- **One clip looped**: `dict_0023` said the same word 28 times, Whisper's classic
  failure. It stays in every figure above.
- **Nothing was lost:** no clip came back empty.

A second full run of all 151 clips came out character for character the same, so
greedy decoding here is repeatable and these numbers can be checked again.

## Other models on the same clips

[`compare/`](compare/) runs other local speech models over these clips, and over
the 252 `held-out` LibriSpeech clips, with the same scoring. What it found is in
[voicearena-models-2026-12-30.md](../results/voicearena-models-2026-12-30.md).

## How much is hearing, and how much is editing

```sh
python3 bench/voicearena/gap.py small.en=vendor/voicearena/raw/small.en.jsonl
```

The references hold what the person meant, not what was said, so even a perfect
transcript scores 8.97% word errors here. [`gap.py`](gap.py) splits a run's errors into
numbers, words that only need leaving out, and the rest. It also gives the limit of an
editor that may only leave words out, and the share of words the person never said, which
is how rewording would show up. Results for larger models are in
[voicearena-turbo-2026-12-31.md](../results/voicearena-turbo-2026-12-31.md).

## How low could it go with perfect cleanup?

```sh
python3 bench/voicearena/ceiling.py turbo=saved.jsonl              # the limit, for an editor that sees the answer
python3 bench/voicearena/cleanup_eval.py saved.jsonl out.jsonl --model qwen3.5:4b   # a real local model, then a guard
python3 bench/voicearena/test_ceiling.py                           # checks; no model or clips needed
```

[`ceiling.py`](ceiling.py) gives the lowest word error rate an editor could reach if it may only leave
out fillers, repeats and corrections, and write numbers the usual way.
[`cleanup_eval.py`](cleanup_eval.py) tries a real model through Ollama. It refuses any server that is
not on this computer, because the clips' text may not be sent to anyone. The findings are in
[docs/DEFAULT_MODE_BLUEPRINT.md](../../docs/DEFAULT_MODE_BLUEPRINT.md).

## What is measured, and what is not

Measured:

- The engine's rules on the CPU, on the app's own `base.en` weights, on 151 clips
  from 71 speakers (43.9 minutes) across seven domains.
- The exact text, word by word, against the reference a person approved.

Not measured:

- **The app.** Metal, the 16-bit caches and the float order could each change a
  word. The port also runs one clip at a time where the lab batches clips.
- **The rest of Cadence's path:** microphone, device resampling, hotkey, insertion,
  and `CadenceCleanup`. The text here is what the engine rules produce, before any
  tidying, so a real dictation would arrive different in both directions.
- **Speed and memory.** Nothing about time is claimed; the run time is only
  reported so a reader knows what it cost.
- **Rivals.** Measuring another app is `bench/rival.sh` on a Mac, never this.
