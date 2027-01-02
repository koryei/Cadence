# The accuracy lab

Answers one question: which change to the way the engine turns sound into words
makes fewer words wrong, and what does it cost?

[PerfBench](../README.md) covers time and memory. This lab covers only accuracy,
on 504 clips from 72 speakers, 9,896 words in all. It reads the same speech
model and follows the engine's own rules for preparing the sound, choosing each
word piece and moving from window to window, so an idea can be tried here long
before anyone touches the engine.

- [Set it up](#set-it-up)
- [Run an idea](#run-an-idea)
- [Read the result](#read-the-result)
- [The clips](#the-clips)
- [The two scoring rules](#the-two-scoring-rules)
- [Where the errors are](#where-the-errors-are)
- [What this found on 2026-12-30](#what-this-found-on-2026-12-30)
- [Encoding only the real sound (2027-01-01)](#encoding-only-the-real-sound-2027-01-01)
- [Joining clauses (2027-01-01)](#joining-clauses-2027-01-01)
- [Quiet and whispered speech (2027-01-01)](#quiet-and-whispered-speech-2027-01-01)
- [What this is not](#what-this-is-not)

## Set it up

`setup.sh` fetches the speech model and LibriSpeech, then builds and checks the
clips. It downloads about 830 MB into `vendor/`, which git ignores, and installs
nothing.

```sh
bench/accuracy-lab/setup.sh
```

The lab itself needs Python with `numpy` and `torch`. Any CPU-only torch works;
there is no graphics card involved.

```sh
python3 -m venv .venv
.venv/bin/pip install numpy torch
```

## Run an idea

Each idea is a setting of `Options` in [`whisper_ref.py`](whisper_ref.py), and a
run is named after the idea:

```sh
.venv/bin/python bench/accuracy-lab/lab.py run today --split tune
.venv/bin/python bench/accuracy-lab/lab.py run beams3 --split tune --beams 3
.venv/bin/python bench/accuracy-lab/lab.py run retry --split tune --retry
```

Results go to `vendor/accuracy-lab/raw/NAME.SPLIT.jsonl`, one line per clip with
the text, every window's settings and how sure the model was. A run that is
stopped and started again skips the clips it already has.

`--split tune` is for trying things out; `--split held-out` is the only one that
counts as a result. They share no speaker. `--sets` also accepts `noise10`,
`noise5`, `quiet12` and `quiet20`, which need `bench/scripts/setup_perf.sh` to
have fetched the cafeteria recording.

## Read the result

```sh
.venv/bin/python bench/accuracy-lab/report.py today beams3 --split tune \
  --english vendor/words_alpha.txt
```

The table is Markdown, one row per run, and the `Change` column compares each
run with the first one clip by clip.

| Column | Meaning |
|---|---|
| WER (95%) | Words wrong, missing or extra, as a share of the true words, with the interval from drawing the clips again 10,000 times |
| Old rule | The same count with British and American spellings kept apart, which is how every figure before 2026-12-30 was counted |
| Change (95%) | How much the error rate moved, and the interval of that difference, clip by clip |
| Better / worse, p | Clips on which this run made fewer or more errors than the first, and the chance of a split at least that uneven if the two were equally good. Below 0.05 is a hint, not a result |
| Spelling, Names, Mistakes | Where the errors are, counted under the old rule: see [below](#where-the-errors-are) |
| Lost | Clips that came back empty, which is the one failure the project will not trade away |
| Repeats | Clips that say the same few words three times in a row, the best-known way Whisper goes wrong |
| Steps | Decoder steps: how many times the engine would run the decoder, or its rows for a beam. This is what makes a run slower, and 3.2 ms each is what it costs on an M5 |
| Encoder s | Seconds of encoder work per clip. It does not depend on the decoding |

## The clips

[`bench/clips/accuracy.json`](../clips/accuracy.json) holds the 504 clips, their
transcripts and one checksum each. 252 are `tune` and 252 are `held-out`; the two
halves share no speaker. Speakers and recordings are ordered by the SHA-256 of
their name, which is as good as random but always the same, so the split cannot
drift.

Half the clips are LibriSpeech test-clean and half test-other, and the two are
very different: test-other is much harder and accounts for nearly all of the
error rate. Report the parts separately when it matters.

[`make_bursts.py`](make_bursts.py) cuts further sets of one and two seconds out
of the same speech, for questions about a 1.5-second dictation. It needs the
published word timings
(<https://zenodo.org/records/2619474>, CC BY 4.0), which `setup.sh` does not
fetch, and it has **not been run yet**: no result here uses it.

## The two scoring rules

`scoring.py` and [`BenchCore`](../Sources/BenchCore/WordErrorRate.swift) use the
same rule, and `test_lab.py` holds the examples that keep them in step.

Both sides are lowercased, punctuation is dropped, hyphens split words, Mr, Mrs,
Dr and St are written out, whole numbers become words, and — since 2026-12-30 — a
British spelling is turned into the American one. That last rule came with the
accuracy lab. It does not change a single character of what the engine says; it
changes what counts as a mistake. On the 504 clips it took 0.14 points off.

Because of that, `report.py` counts every run twice: once with the spellings
matched (`WER`) and once without (`Old rule`). A figure from before the rule
arrived is an `Old rule` figure, and the two must never be compared.

## Where the errors are

The `kinds` function in [`scoring.py`](scoring.py) splits the errors of the old
rule into three buckets, so that a change can be aimed at the right one:

- **Spelling**: one side is the other's British form, such as `favour`/`favor`.
- **Names**: the true word is not in a list of ordinary English words, so it is
  a name or another rare word. The list is
  [words_alpha.txt](https://github.com/dwyl/english-words), 370,105 words, about
  4 MB, and is **not** committed: pass it with `--english` when it matters.
  Without it, every non-spelling error counts as a mistake.
- **Mistakes**: everything else, added words included.

The split is rough by design. A rare ordinary word counts as a name, and a
possessive is judged by the word it belongs to, so `albert's` is a name and
`don't` is not.

## What this found on 2026-12-30

One change to how words are counted was made, and four ways of choosing words
were tried. `tune` is for screening; `held-out` is the result, and the two halves
share no speaker. A run is only believed when it moves `held-out`.

### The starting point

| Split | Part | Clips | Words | WER | Old rule |
|---|---|---:|---:|---:|---:|
| held-out | both | 252 | 4,804 | **7.31%** | 7.45% |
| held-out | test-clean | 140 | 2,804 | 4.56% | 4.71% |
| held-out | test-other | 112 | 2,000 | 11.15% | 11.30% |
| tune | both | 252 | 5,092 | 7.88% | 8.05% |
| tune | test-clean | 140 | 3,095 | 3.07% | 3.26% |
| tune | test-other | 112 | 1,997 | 15.32% | 15.47% |

The `tune`/test-clean figures land within a hundredth of the 3.25% the project
reported on its 24 clips, which is what makes this set believable. The whole set
is much higher only because half of it is test-other.

Where the 358 errors of `held-out` are: **5 spelling**, **23 names** and **330
mistakes**. Names are one error in fifteen, so they are not the problem. The mistakes are
confident mishearings of ordinary words: `and` heard as `in`, `a` as `the`,
`two` as `to`, `mine` as `my`.

### 1. British and American spellings: a real gain, and free

| Split | Before | After |
|---|---:|---:|
| held-out | 7.45% | **7.31%** |
| tune | 8.05% | **7.88%** |

0.14 points, no change to the engine, no cost when dictating. It is a change to
what counts as a mistake, which is why every table here shows both counts.

### 2. A personal dictionary in the prompt: worse, and unaffordable

The run put 72 names and terms — the kind a person really keeps — before the
start token, as OpenAI does for earlier text.

| Split | Run | WER | Old rule | Change | Better / worse | p | Steps |
|---|---|---:|---:|---|---:|---:|---:|
| held-out | today | 7.31% | 7.45% | | | | 28.5 |
| held-out | prompt | 8.93% | 9.08% | **+1.62** (+0.27 to +3.38) | 23 / 33 | 0.229 | 207.7 |
| tune | today | 7.88% | 8.05% | | | | 30.6 |
| tune | prompt | 6.36% | 6.54% | −1.51 (−6.59 to +1.44) | 25 / 30 | 0.590 | 209.8 |

The `tune` half looks like a 1.5-point gain. It is not: one clip in that half
looped, and any change of seed breaks the loop. Without that clip the prompt is
**0.67 points worse** than today (5.86% to 6.53%). On `held-out`, where nothing
looped, it is 1.62 points worse.

The cost is the reason this can never ship: 181 word pieces must each pass
through the decoder before the first word, and a decoder step costs 3.2 ms on the
M5, so a prompt of that size adds about **580 ms** to every dictation. The
engine runs one command buffer per token; even a batched prefill would still pay
the decoder work for 181 positions.

**What if the prompt held the answer?** One more run fed each clip its own rare
words, which is a dictionary no one could have. It fixed half the name errors
(25 to 12) and broke as many words elsewhere (mistakes 376 to 394), for **+0.10
points** on `tune`, with no gain there and none on `held-out`. A perfect vocabulary does not pay
for itself.

### 3. A wider beam: worse, for three times the decoder

| Split | Run | WER | Old rule | Change | Better / worse | p | Steps |
|---|---|---:|---:|---|---:|---:|---:|
| held-out | today | 7.31% | 7.45% | | | | 28.5 |
| held-out | beam 3 | 8.47% | 8.62% | **+1.17** (−0.23 to +3.62) | 15 / 20 | 0.500 | 86.0 |
| tune | today | 7.88% | 8.05% | | | | 30.6 |
| tune | beam 3 | 5.54% | 5.71% | −2.34 (−7.15 to +0.12) | 17 / 12 | 0.458 | 87.8 |
| tune | beam 5 | 7.72% | 7.89% | −0.16 (−0.47 to +0.17) | 16 / 10 | 0.327 | 151.0 |

Beam 3 repaired the looping clip, which looks like the point of the change.
It is a lottery, not a property: beam 5 loops on the same clip, 224 words of
`1-2-1-2`, in 1,117 steps. Beam search follows the likeliest path, and when the
model is sure it is right a wider beam follows it too. On `held-out`, where
nothing looped, a wider beam is 1.17 points worse than today: searching for a
likelier sentence is not the same as hearing the most likely words.

### 4. Retry when the model is unsure: nothing to find

OpenAI's fallback re-decodes a window at a rising temperature when the text
repeats itself or the average is below −1.

| Split | Run | WER | Change | Better / worse | Steps |
|---|---|---:|---|---:|---:|
| held-out | today | 7.31% | | | 28.5 |
| held-out | retry | 7.31% | +0.00 (+0.00 to +0.00) | 0 / 0 | 28.8 |
| tune | today | 7.88% | | | 30.6 |
| tune | retry | 6.30% | −1.57 (−4.96 to +0.00) | 1 / 0 | 33.7 |

On `held-out` it changes nothing at all: not one clip. On `tune` it touched one
clip, took 1,022 decoder steps to do it (4.5 times the 225 it replaced) and left
it looping anyway.

The reason is the detector, not the fallback. Of 262 windows in `held-out`, five
are flagged as unsure; three of those were already right, and only two of the
140 clips that contain an error are ever flagged. **The model is confidently
wrong, so a test for uncertainty cannot find the errors.**

The cheapest version of the idea, a second, wider pass on the flagged windows
alone, was run as `retry-beams3` and confirms it: **+0.00 points on `held-out`
and +0.00 on `tune`**, for 28.6 steps instead of 28.5. On the looping clip it
kept the loop, because the loop's average log probability (−0.16) is higher than
the correct sentence's (−0.35). A rule that keeps the more confident answer
therefore cannot repair a loop: the loop *is* the more confident answer.

### 5. Allowing only words from a list: nothing, and it forbids the fix

A list of the 37,510 word pieces that some English word is spelled with blocks
anything else.

| Split | Run | WER | Old rule | Change | Better / worse | p | Steps |
|---|---|---:|---:|---|---:|---:|---:|
| tune | today | 7.88% | 8.05% | | | | 30.6 |
| tune | only words | 5.71% | 5.89% | −2.16 (−7.00 to +0.37) | 13 / 17 | 0.585 | 27.1 |

Every point of that −2.16 is the looping clip, which the restriction happened to
break. On the other 251 clips it is **5.90% against today's 5.86%**: nothing, 13
better and 17 worse, with fewer decoder steps because a blocked piece ends a
sentence sooner. It was not run on `held-out`, because it cannot help where the
errors are: it can only change a word the engine wrote that no dictionary has,
which is 38 of the 358 errors, and nearly all of those 38 are names or invented
words — exactly what the list forbids. A restriction cannot write `Cadence`; it
can only refuse `K-dins`.

### What this means for the next change

- The one honest accuracy gain here is the spelling rule, and it is a change to
  the ruler, not to the engine.
- No decoding idea pays for itself. Each one that touched accuracy cost between
  one and seven times the decoder work, and every run that looked good on `tune`
  was riding the same looping clip.
- Names are 23 of the 358 errors, about one in fifteen, and the place to fix them
  is the personal dictionary, after decoding, where a person can also write down
  how the engine hears a word: the entry `Cadence`, heard as `k dins`, already
  matches `K-dins` today because the matcher ignores the hyphen, as the
  `Corey-Eye` test shows. That costs no decoding time at all.
- One window in 262 can produce two points of error rate on its own. Any future
  accuracy claim on a small set should be checked on a second one.

## Encoding only the real sound (2027-01-01)

With `large-v3-turbo`, `--real` encodes only the sound that is there and lets it look at keys and
values of silence that were encoded once ([patch 0012](../../engine/README.md#what-we-changed)
does the same in the engine). The question is whether that costs accuracy. Half of the clips of each
split were used, spread evenly over the lengths, because a full window takes the CPU minutes.
16-bit weights, WER as in the tables above.

| Split | Clips | Full window | Real sound only | Change (95%) | Better / worse | p |
|---|---:|---:|---:|---|---:|---:|
| held-out | 126 | 2.28% | 2.53% | +0.25 (-0.16 to +0.69) | 5 / 9 | 0.424 |
| tune | 126 | 2.44% | 2.83% | +0.38 | 4 / 11 | 0.118 |

- **The words are close, not the same.** They were identical in 109 of 126 held-out clips and 101 of
  126 tune clips.
- **No clip came back empty or looped,** and the last word went missing in 2 clips instead of 1 on
  held-out, and in 2 both ways on tune.
- **A small loss cannot be ruled out.** Neither difference is beyond chance, but both point the same way.
  About half of the extra errors on tune are words written together, such as "tonight" for "to night",
  which count as up to two errors each.
- The clips are read aloud and last 2 to 20 seconds. Real dictation still has to be tried.

```sh
.venv/bin/python bench/accuracy-lab/lab.py run turbo-full --split held-out --sets clean --limit 96 --model TURBO.bin
.venv/bin/python bench/accuracy-lab/lab.py run turbo-real --split held-out --sets clean --limit 96 --model TURBO.bin --real
```

## Joining clauses (2027-01-01)

While the key is held, the app transcribes at pauses, and at the release only what came after the last good
pause. The question is whether that costs accuracy. The app's own Swift code ran through PerfBench, with a
stand-in engine that passed each clip to this lab's version of `large-v3-turbo` (`--real`, 8-bit weights
written out in 16 bits). "Whole" is the same code with joining switched off.

| Clips | Count | Words | Errors, whole | Errors, joined | Better / worse | Really joined |
|---|---:|---:|---:|---:|---:|---:|
| held-out, natural pauses, up to 12 s | 109 | 1,662 | 61 | 59 | 2 / 1 | 5 |
| held-out, two sentences with a pause, up to 20 s | 44 | 1,343 | 61 | 61 | 0 / 0 | 15 |
| held-out, two sentences, clips not looked at before | 43 | 1,360 | 35 | 38 | 1 / 3 | 18 |
| tune, two sentences with a pause, up to 13 s | 50 | 1,123 | 57 | 67 | 0 / 5 | 21 |

- **No word was lost or repeated at a join** in any of these clips.
- **The model mishears a little more with less of the text.** On `tune`, five clips got worse, mostly names
  ("Rachel Lake" became "Rachel Leak") and one very short last sentence.
- **One sentence did come twice in an earlier version.** At a pause after a comma, the model made up the rest
  of the sentence from an earlier one. Five words in a row that come twice now rule out a cut. That rule was added
  after seeing it on `held-out`, so the third row uses clips nobody had looked at.
- **Few natural pauses could be used:** 5 of 109 read sentences. Most pauses were inside a sentence, where
  the rules do not allow a cut. Dictations of several sentences should gain more, which has to be measured.
- Clips longer than these limits were left out, because the CPU takes too long for them.

## Quiet and whispered speech (2027-01-01)

The idea was to make quiet speech up to 20 dB louder before the engine hears it. **It does not help, so the
app does not do it.** [`quiet.py`](quiet.py) set clips to a chosen loudness, mixed in a real room and had them
transcribed as they were, with equal gain, and with more gain for the quiet moments ("compressed", soft knee).
A limiter kept both from clipping.

| Model | Speech | Change | Clips | Words | Errors before | Errors after | Better / worse | Same text |
|---|---|---|---:|---:|---:|---:|---:|---:|
| turbo | quiet voice | equal gain | 38 | 469 | 3 | 2 | 1 / 0 | 37 |
| turbo | quiet voice | compressed | 53 | 662 | 6 | 10 | 0 / 4 | 48 |
| turbo | whisper | equal gain | 16 | 190 | 17 | 17 | 0 / 0 | 15 |
| turbo | whisper | compressed | 48 | 544 | 63 | 64 | 4 / 4 | 34 |
| `base.en` | quiet voice | equal gain | 44 | 537 | 28 | 21 | 5 / 1 | 28 |
| `base.en` | quiet voice | compressed | 52 | 633 | 33 | 36 | 4 / 5 | 33 |
| `base.en` | whisper | equal gain | 11 | 136 | 37 | 32 | 3 / 2 | 5 |
| `base.en` | whisper | compressed | 41 | 479 | 101 | 107 | 5 / 8 | 24 |

- **Turbo already levels every recording.** The engine moves the loudest point to one level, by up to 30 dB
  ([patch 0012](../../engine/README.md#what-we-changed)), so equal gain cancels out.
- **The model is what matters.** On the same clips without gain, turbo got 4 of 642 words of a quiet voice
  wrong and `base.en` 34. Of a whisper it was 62 and 106 of 516.
- **With `base.en`, equal gain may help a little** (p = 0.22, not a result). That model is no longer the default.
- **A clip can appear at several levels,** so the rows hold fewer independent voices than clips: 18 voiced speakers,
  16 whispers by one man into a phone, and 16 studio whispers by four speakers. The `base.en` run was stopped
  early. Its order was random, so the clips it covers are still a fair sample.

### Pauses in quiet speech

Live Stream Mode ends a phrase at a pause of 0.7 s, and took soft speech for one. `quiet.py pauses` counts that
on 72 recordings, each at several levels:

| | Clips | Cut in mid-speech before | Now |
|---|---:|---:|---:|
| Normal voice or whisper, -25 dB | 72 | 0 | 0 |
| Quiet, -50 and -55 dB | 144 | 27 | 13 |
| Faint microphone, -65 dB | 72 | 12 | 6 |
| Nobody speaks, 8 minutes: phrases | | 23 | 23 |

- **Soft sounds only keep a phrase open.** Letting them start one as well heard faint microphones better, but it also
  picked up faint singing in the living room recording: 29 texts would have been typed there instead of 12.
- **Singing and distant voices are still typed,** as before. The check for a voice cannot tell who it belongs to.
- **Still open:** through the faint microphone, most sentences never count as speech in Live Stream Mode, and are typed
  only at its end. Whether any real Mac microphone is that faint has to be measured.

### Run it again

`FOLDER` needs these, none of which may be committed:

- `lab/`: `accuracy.json` and `clean/` from this lab.
- `demand/OOFFICE` and `demand/DLIVING`: `ch01.wav` of each, from the 16 kHz files of
  [DEMAND](https://zenodo.org/records/1227121) (CC BY 4.0).
- `hebrish/`: the first two `train` files of
  [Whispered-Sentences](https://huggingface.co/datasets/Hebrish/Whispered-Sentences) (CC BY 4.0).
- `paired/`: `chosen.csv` (columns `audio` and `text`) and its recordings. These were 24 whispers, task 2 of
  [whisperedAudio-benchmark](https://huggingface.co/datasets/Malfaro43/whisperedAudio-benchmark). They come from
  Expresso, which may not be used commercially, so they only serve to measure.

Besides `numpy` and `torch` it needs `scipy`, `soundfile` and `pyarrow`.

```sh
.venv/bin/python bench/accuracy-lab/quiet.py run FOLDER TURBO.bin turbo.jsonl --real
.venv/bin/python bench/accuracy-lab/quiet.py report turbo.jsonl
.venv/bin/python bench/accuracy-lab/quiet.py pauses FOLDER
```

## What this is not

- It is not the engine. It is a port of the engine's rules onto the CPU, using
  the same `ggml` file. It cannot show that Metal, the 16-bit caches or the
  float order change anything.
- It measures nothing about time or memory. `Steps` and `Encoder s` are counts,
  not seconds, and they are turned into milliseconds only by the figures the
  benchmark measured on the M5.
- It does not record, insert or clean up. The microphone, the hotkey, the app and
  its windows are all outside it.
