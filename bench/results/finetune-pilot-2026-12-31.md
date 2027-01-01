# The fine-tuning pilot (2026-12-31)

**Short answer: it works a little.** A `small.en` trained to leave out hesitations and write
figures makes 7.23% word errors on Voice Arena after Cadence's text rules, against 7.74% for
the untouched model. That gain could still be chance (95% interval: 1.18 points better to
0.11 worse). Wispr Flow is at 3.75%. **This does not beat it.**

Counted over all clips, it adds no more words and drops no more than `small.en`. Single clips can
still get worse, and one meaning was turned round (see Limits). The app does not use this model.
Fine-tuning is paused.

## The exam: 151 Voice Arena clips, scored once

Both are 8-bit files, run through the accuracy lab's CPU copy of the engine's rules, on a
Linux computer. Not the app, and not a Mac. Dev and held are 76 and 75 clips. Neither was used
for training or for choosing the checkpoint.

| | small.en | tuned | Wispr Flow |
|---|---:|---:|---:|
| WER, raw | 8.27% | **7.40%** | 3.75% |
| WER, after the text rules | 7.74% | **7.23%** | |
| of which dev / held | 8.20 / 7.29% | 7.81 / 6.66% | |
| Zero-edit, after the text rules | 15 | **18** | 30 |
| of which dev / held | 5 / 10 | 9 / 9 | |
| Words nobody said, after the text rules | 160 | 157 | |
| Words dropped that should have stayed | 206 (3.09%) | 200 (3.00%) | |

- **Raw**, the gain is 0.87 points (95% interval 0.28 to 1.51). After the text rules it is
  0.51, because the rules already repair part of the same things.
- 41 clips got better and 31 worse after the text rules. Six became zero-edit and three no longer are.
- **Most of the gain is words left out** (1.82 to 1.38 points). Number writing hardly moved
  (2.49 to 2.48), although it was practised, and neither did mishearing (3.48 to 3.42).
- [`gap.py`](../voicearena/gap.py) counts unsaid words in another way, for every word written, and finds 5.02%
  before and 5.19% after. The tuned model writes fewer words, which raises such a share.

## Validation: people and voices it was not trained on

720 clips and 24 without speech, judged from the exported file.

| | small.en | tuned |
|---|---:|---:|
| Words nobody said | 930 (3.70%) | 571 (2.29%) |
| Words dropped that should have stayed | 845 | 656 |
| Words over silence | 2 | 0 |
| WER: meetings / audiobooks / our own clips | 14.06 / 2.54 / 26.00% | 9.58 / 2.11 / 15.97% |

The gain here is much larger than on the exam. The model got good at our kind of clips, and
only part of that carries over to other people's dictation.

## What it took

Six runs faced the strict gate, from pilot1 on. One passed.

| Run | What was different | Outcome |
|---|---|---|
| explore3 | first run with all sources | Passed the gate of that time, then rejected: it deleted whole sentences. The gate was made stricter |
| pilot1 | more examples, stricter gate | Stopped: stretches of words gone in 19 of 240 of our own clips |
| gentle-a | no clips in which something is taken back | Stopped: "Thank you." over silence |
| gentle-b | lower learning rate | Stopped: three reasons |
| gentle-c | more weight on silence | Stopped: "Yeah." over silence |
| **gentle-d** | silence taught from where the engine starts | **Passed at all six checkpoints. Step 900 was used** |
| gentle-e | trains the part that hears, too | Stopped: invented words in 8 audiobook clips, cured in 5 |

All of it, with three short trial runs before, cost $1.67 on Modal's own meter.

## Limits

- **It does not apply corrections such as "Tuesday, no wait, Wednesday".** Teaching that
  made the model drop sentences nobody took back, so it was left out of our own clips.
- **It can still turn a meaning round.** One validation clip said "We should, um, sorry, I
  can't make it" and came out as "We should make it". The gate counts words and cannot see that.
- The training has 30.5 hours of real speech and 2.3 hours of our own clips in clear synthetic voices.
- Nothing was measured on a Mac. The engine needs the draft #79 to read an 8-bit file.

The model file is not in the repository. Its SHA-256 begins with `eb956937ed296117`.
