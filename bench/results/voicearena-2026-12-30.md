# Voice Arena Zero Edit Rate — 2026-12-30

The share of the public Voice Arena dictation clips that Cadence's text matches
exactly. Measured to find out what we are trying to beat, not to publish a rank.

## What produced these numbers, and what did not

- **Text from:** bench/accuracy-lab/whisper_ref.py, the accuracy lab's CPU port of whisper.blood's rules
  (`bench/accuracy-lab/whisper_ref.py`, git blob `14bc243e40a5`).
- **Not the shipped engine.** That is `whisper.blood`: Blood 0.0.22 and Metal shaders,
  linked against Apple's Metal and Foundation frameworks. It does not build or run on
  Linux, so the app's own binary could not produce this number here. The errors are in
  [README.md](../voicearena/README.md). Everything below describes the CPU port of the
  engine's rules, on the app's own weights. It is the closest thing to Cadence's accuracy
  that can be measured on this machine, and it is not the app.
- **Model:** `ggml-base.en.bin`, `a03779c86df33230…`, the app's own base.en weights.
- **Machine:** Linux-7.0.0-48-generic-x86_64-with-glibc2.43, 20 processors, CPU only: no Metal, no CUDA,
  6 worker processes. Python 3.14.4, torch 2.16.0+cpu.
- **Clips:** 151 of 151 in the public test split, 71 speakers, 43.9 minutes, 7 domains.
- **Decoding:** the accuracy lab's defaults, greedy, unchanged for this set (`Options()` in `bench/accuracy-lab/whisper_ref.py`).
- **Run:** started 2026-12-30T21:07:01Z, 259 s of wall clock for 43.9 minutes of speech. Nothing about speed is claimed: the figure is here only so a reader knows what the measurement cost.
- **Empty answers:** 0 clips came back with no text at all.
- **Data licence:** CC BY-NC-4.0. The recordings and the reference texts stay in
  `vendor/`, which git ignores. None is quoted here.

**The published leaderboard is not this metric.** Each Zero Edit Rate Voice Arena reports
is a 3-of-5 majority of five language-model judges answering "could this
draft be sent as it is?". The figure below is exact string equality. It is far stricter,
so it is not a rival's number and must never be set beside one as if the two measured
the same thing.

## The three numbers

| Number | Result | What it means |
|---|---:|---|
| **Exact Zero Edit Rate** | **7/151 = 4.6%** | The text equals the reference character for character, once the whitespace around it is trimmed and a CRLF file is read as an LF one. A capital letter, a full stop or a paragraph break counts. |
| **Words-only word error rate** | **688/6664 = 10.3%** | Words wrong, missing or extra, with capital letters, punctuation and whitespace ignored, under the project's own word rule. 31 of 151 clips (20.5%) had no word errors at all. |
| **Formatting-only gap** | **21 clips** | Clips that would match exactly if only the writing were fixed, under the stated rule below: the rate would be 18.5%. **An estimate, not a measurement.** |

Counted the way `RivalScoring.swift` counts it, which splits both sides on whitespace and so
cannot see a paragraph break: 13/151 = 8.6%. That is how a
run of `RivalBench` on a Mac will score Cadence, and it is 6 clips higher than
the headline. Every one of those is a clip whose only fault is a line break where a space belongs.

**The formatting estimate's rule.** Both sides are lowercased; punctuation, hyphens and
paragraph breaks are dropped; a number written as a numeral or in words is read the same
(`4,000`, `4000`, `four thousand`, `$4,000`), including decimals (`4.3` / `four point three`),
ordinals (`31st` / `thirty first`) and a number stuck to a letter (`v2` / `v two`). Then the
two sides are compared. Nothing else is forgiven: a date written `1/6` for `January 6`, an
address written `priya dot raman at` for `priya.raman@`, or a mark that changes the meaning
of a sentence all still count as failures. So this figure is a floor for what a real formatter
could achieve, and it says nothing about whether such a formatter can exist or what it costs.

## By domain

| Domain | Clips | Exact | Exact ZER | Word errors | Words | Words-only WER | No word errors | Formatting gap | Estimated ZER |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| email | 22 | 0 | 0.0% | 84 | 1089 | 7.7% | 22.7% | 4 | 18.2% |
| work_chat | 24 | 2 | 8.3% | 65 | 558 | 11.6% | 29.2% | 5 | 29.2% |
| personal_messaging | 25 | 1 | 4.0% | 53 | 613 | 8.6% | 32.0% | 5 | 24.0% |
| ai_prompt | 22 | 2 | 9.1% | 134 | 892 | 15.0% | 18.2% | 2 | 18.2% |
| docs_notes | 22 | 1 | 4.5% | 95 | 697 | 13.6% | 13.6% | 2 | 13.6% |
| code | 26 | 1 | 3.8% | 116 | 842 | 13.8% | 15.4% | 3 | 15.4% |
| long_form | 10 | 0 | 0.0% | 141 | 1973 | 7.1% | 0.0% | 0 | 0.0% |
| **all** | 151 | 7 | 4.6% | 688 | 6664 | 10.3% | 20.5% | 21 | 18.5% |

`Formatting gap` is the number of clips in that row that only the writing spoiled.
`Estimated ZER` adds them to the exact matches and divides by the clips. It is the
same estimate as above, split by domain.

## What went wrong

One cause per failed clip, so the counts add up. The rules are tried in this order and
the first that fits wins: a retraction the text kept, a number written another way, wrong
words, a paragraph break in the wrong place, a wrong final mark, then everything else. A clip with
both a wrong word and a missing full stop is counted as wrong words, because that is the
fault a person would have to fix by hand. Rules in [score.py](../voicearena/score.py).

| Cause | Clips | Of all clips | Of failed clips |
|---|---:|---:|---:|
| wrong words | 118 | 78.1% | 81.9% |
| paragraph break differs | 20 | 13.2% | 13.9% |
| other | 3 | 2.0% | 2.1% |
| self-correction not applied | 2 | 1.3% | 1.4% |
| missing terminal punctuation | 1 | 0.7% | 0.7% |
| **failed clips** | **144** | **95.4%** | 100.0% |

Of the 3 clips under `other`, 0 differ only in capital letters.

Of the 20 clips whose paragraph break differs, 16 have more line breaks in the text than in the
reference and 4 have fewer. The engine starts a new line at most sentence ends, where the
reference keeps a paragraph going, so a formatter would have to decide where a paragraph ends,
which is understanding, not punctuation.

3 clips contain a phrase that takes something back and the text kept it. In 2 of them that was
the only fault, which is what the table counts; in the rest a word was also misheard, so they
are counted as wrong words. The detector is a list of phrases, not an understanding of the
sentence, so it finds retractions worded the way people usually word them and can miss others.

**Clips without word errors that are still failures.** 3 clips have no word errors and are not
in the formatting gap either. They differ by a mark inside the text, such as a dropped
apostrophe (`account's` against `accounts`) or the colon of a time (`7:15` against `715`), which
the word rule drops before comparing and the formatting rule keeps. They stay failures rather
than being counted as formatting that a formatter could have fixed.

**Repetition loops.** Clips that repeat one word five or more times in a row: 1 of 151. The
longest is `dict_0023`, where one word is said 28 times. That is Whisper's best-known way of
going wrong, every one of those words counts as an extra word, and no formatter removes them.

## The ten worst clips

Most word errors first, then the longest. Clips are named by id only: the dataset's
licence keeps its sentences out of public places.

1. `dict_0023`: ai_prompt, 26.7 s, wrong words (43 word errors)
2. `dict_0533`: long_form, 62.7 s, wrong words (26 word errors)
3. `dict_0544`: long_form, 67.9 s, wrong words (25 word errors)
4. `dict_0228`: ai_prompt, 15.7 s, wrong words (18 word errors)
5. `dict_0551`: long_form, 71.9 s, wrong words (16 word errors)
6. `dict_0539`: long_form, 65.1 s, wrong words (16 word errors)
7. `dict_0119`: long_form, 85.8 s, wrong words (15 word errors)
8. `dict_0351`: code, 25.7 s, wrong words (15 word errors)
9. `dict_0565`: long_form, 90.2 s, wrong words (12 word errors)
10. `dict_0014`: ai_prompt, 16.0 s, wrong words (12 word errors)

## What this is not

- **Not the app.** The engine's binary needs Metal and macOS; this is the accuracy lab's
  port of its rules on the CPU. Metal, the 16-bit caches and the float order could all
  change a word, and the port runs one clip at a time where the lab batches clips.
- **Not the app's whole path.** No microphone, no resampling from a device, no hotkey, no
  insertion, no CadenceCleanup. The text here is what the engine rules produce, before
  any tidying. Cadence's own cleanup runs after this point and would change these numbers.
- **Not a rival's number.** 7/151 is exact string equality. The published
  Zero Edit Rates are five-judge majorities. They are different rulers.
- **Not a speed or memory result.** Nothing about time or memory is measured here.
- **Not the whole dataset.** Every clip of the public test split, 151 of them, but nothing
  from the training or validation splits, which were not downloaded.
