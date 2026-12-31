# Morning scoreboard: small.en, less memory and a faster decoder on an M5

Measured in the night of 2026-12-30 to 31 with PerfBench, on `held-out` clips.

## In short

| Goal | Today (`base.en`) | With `small.en` | Target | Met? |
|---|---|---|---|---|
| Short bursts (1.5 s), median / p95 | 81 / 85 ms | 226 / 234 ms | p95 under 80 ms | No, neither |
| 20 s clips over 500 ms | 0 of 24 | **12 of 24** | at most 5% | `base.en` only |
| Wrong words, clean speech | 7.70% | **4.83%** | as low as possible | `small.en` is clearly better |
| Wrong words, loud cafeteria | 15.92% | **9.33%** | | `small.en` is clearly better |
| Peak memory | 305 MB | 605 MB | under 1.8 GB | Yes, both |
| Peak memory, weights read in place | **88 MB** | **139 MB** | | Built, but the app does not use it yet |

- **`small.en` is not ready to be the default.** It makes over a third fewer mistakes, but
  misses the 500 ms limit on half of the 20-second clips and a sixth of the 15-second ones.
- **Memory is no longer the obstacle.** Reading the weights in place gives the same text at
  the same speed.
- **Keeping the GPU awake is worth building.** It saved about 9 ms with `base.en` and 21 ms
  with `small.en`, with very little work.
- **Shortening the audio window (#25) should be dropped.** It was slower and less accurate.

"Today" is the app before tonight's changes. No clip came back empty and none failed, in any run.

## How it was measured

- MacBook Air Mac17,3: Apple M5, 10 cores, 16 GB, macOS 27.4 (26D5036l)
- Mains power, low power mode off, memory pressure normal, heat "fair" or "nominal"
- Nobody used the Mac. Runs that were interrupted were stopped and repeated
- Text is not inserted anywhere (`--insert none`), and there is no real microphone
- Memory is Cadence's dictation code plus the engine, not the whole app
- One job at a time. The two sides of a comparison take turns on every clip
- With 12 clips of a length, p95 is simply the slowest one

## 1. small.en against base.en

A is `base.en` on the engine of `main` before tonight (5990b94). B is `small.en` on the engine
with less memory, the queued decoder and the warm request (#21, #24 and #43, at 7d43217).
A full run: 44.6 minutes for speed and 27.5 for accuracy, 00:54 to 02:07.

Key release until the text is ready, in ms:

| Clips | A median | A p95 | B median | B p95 | B over 500 ms |
|---|---:|---:|---:|---:|---:|
| 1.5 s (48) | 81 | 85 | 226 | 234 | 0% |
| 5 s (24) | 92 | 120 | 266 | 458 | 0% |
| 15 s (24) | 143 | 178 | 385 | 555 | 16.7% |
| 20 s (24) | 190 | 248 | 537 | 891 | **50.0%** |
| First run, 1.5 s (4) | 75 | 78 | 207 | 209 | 0% |

| | A | B |
|---|---:|---:|
| Peak MB | 304.7 | 605.1 |
| Average MB while active | 276.9 | 579.2 |
| Key press until the engine is ready, median ms | 140 | 302 |
| Presses dropped, 0 ms between dictations | 12 of 24 | 12 of 24 |
| Presses dropped, 100 ms between | 0 of 24 | **12 of 24** |
| Presses dropped, 300 ms between | 0 of 24 | 0 of 24 |

Cadence ignores the key while it is still busy. With `small.en` it is busy for longer.

| Clips (252 each) | A wrong words | B wrong words | Change in points, 95% interval | Last word missing, A / B |
|---|---:|---:|---|---|
| Clean | 7.70% | 4.83% | -2.87 (-4.01 to -1.92) | 4 / 4 |
| Noise 10 dB below the speech | 10.85% | 6.54% | -4.31 (-7.09 to -2.58) | 6 / 5 |
| Noise 5 dB below the speech | 15.92% | 9.33% | -6.60 (-7.89 to -5.37) | 7 / 8 |
| Last word 12 dB quieter | 7.56% | 4.91% | -2.64 (-3.41 to -1.92) | 7 / 7 |
| Last word 20 dB quieter | 8.06% | 5.18% | -2.87 (-3.80 to -2.03) | 13 / 11 |

Every one of these word error rates equals the one from the
[M4 Pro](m4pro-model-and-engine-2026-12-30.md).

## 2. The engine changes, each against `main`, with base.en

| Change | 1.5 s, median / p95 | 15 s, median / p95 | Peak MB | Text |
|---|---|---|---|---|
| #21, less memory | 84 / 90 to 84 / 88 | 153 / 209 to 152 / 206 | 303 to **228** | identical |
| #24, queued decoder | 84 / 92 to 81 / 89 | 155 / 209 to **138 / 196** | 304 to 304 | identical |
| Both | 85 / 88 to 81 / 93 | 151 / 199 to 140 / 193 | 303 to 229 | identical |
| #25, shorter window (500 ms) | 80 / 84 to **377 / 384** | 141 / 181 to **307 / 605** | 303 to 303 | **changed** |

"Identical" means all 504 held-out runs (clean, and with a very quiet last word) and all 48
speed clips. "Both" was measured with an engine that also held the unused code of #25 and #43.

**#25 in detail.** Wrong words rose from 7.70% to 9.22% on clean clips and from 15.92% to
27.00% in loud noise. The last word went missing on 4 of 48 speed clips where it had not
before. Ten of 24 quick presses were dropped. The time fits an answer that runs on to the
token limit and is then done again at full length, but we did not check that.

## 3. Reading the weights in place

`whisper_blood prepare` saves the weights once as the GPU needs them, and a session then reads
that file directly. It is part of #21. **The app does not use it yet.** Both sides are the
engine with all changes; only the weights differ.

| | `base.en`, copied | in place | `small.en`, copied | in place |
|---|---:|---:|---:|---:|
| Peak MB | 229.8 | **87.9** | 604.1 | **138.5** |
| Average MB while active | 208.4 | 68.2 | 577.0 | 119.4 |
| 1.5 s clips, median / p95 ms | 83 / 87 | 80 / 87 | 227 / 235 | 224 / 233 |
| 15 s clips, median / p95 ms | 142 / 185 | 136 / 199 | 395 / 559 | 380 / 559 |
| Press until ready, median ms | 144 | 123 | 304 | 250 |
| Extra file on the drive, MB | 0 | 148 | 0 | 488 |

- The text was the same on all 252 clean clips and 48 speed clips, with both models.
- **Part of this is accounting.** The GPU still reads the weights from memory. But macOS may
  drop those pages when memory is short, and does not charge them to Cadence.
- Not tried: a Mac that is short of memory, where they may have to be read from the drive again.

## 4. Keeping the GPU awake

The engine alone, 1.5 s clips after 3 seconds of rest, 12 requests per row, #43's `warm.py`.

| While speaking | `base.en` median / slowest ms | `small.en` median / slowest ms |
|---|---:|---:|
| Nothing, as today | 76.1 / 79.6 | 229.3 / 240.3 |
| A tiny job every 500 ms | **67.7 / 72.2** | **207.7 / 212.0** |
| A tiny job every 100 ms | 67.9 / 69.7 | 207.8 / 210.6 |
| 20 times the work, every 100 ms | 68.3 / 82.1 | 208.3 / 211.0 |

One job of about 0.6 ms twice a second is enough, and more does not help. The encoder itself
did not get faster, so the saving is probably that the GPU starts sooner. Nothing in these runs sent
this from the app. Taken off the 85 ms above, it would bring bursts under 80 ms with `base.en`.
**That is a sum, not a measurement.** Battery use was not measured either.

## 5. small.en with smaller weights

The engine cannot read these models, so they were expanded to 16 bits first. **This shows
accuracy only.** The gain in speed or memory is unknown.

| Weights | Clean | Noise 5 dB | Same text as 16-bit, clean |
|---|---:|---:|---:|
| 16-bit | 4.83% | 9.33% | |
| 8-bit (Q8_0) | 4.89% | 9.14% | 245 of 252 |
| 5-bit (Q5_1) | **7.76%** | 9.58% | 200 of 252 |

8-bit keeps the accuracy. 5-bit does not do so reliably: its interval on clean clips, 4.28% to
14.14%, is so wide that a few clips must have gone badly wrong.

## Not done

- **M4 Pro:** the speed run of `small.en` with weights in place. The owner was using that Mac.
- The microphone, the real hotkey, inserting into apps, processor and GPU use while idle, battery.
- `main` as it is now. It also holds #50, whose engine patch changes where recordings of a
  minute or more are cut. The clips here are shorter.
- The word error ceiling in [GOALS.md](../../GOALS.md), 7.31%, came from a copy of the engine's
  rules on a Linux processor. The real engine gives 7.70% on both Macs, before and after these
  changes. The owner may want to correct the ceiling.

## Run it again

The runner is on the branch `perf/10wh-stacked` at 0c79aa2: `bench/10wh/overnight.py`, blocks 1
to 4. The raw results stay on the M5.
