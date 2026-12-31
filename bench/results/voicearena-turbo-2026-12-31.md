# Which speech model could reach 3% on Voice Arena? (2026-12-31)

**Short answer: none by itself.** Whisper large-v3-turbo is the best model tried. It makes
7.0% word errors after Cadence's text pipeline, against 7.7% for `small.en` in the same
program and 3.75% for Wispr Flow. It is also too slow: its encoder alone takes about
480 ms or more on an M4 Pro.

**Most of the gap to Wispr Flow is not hearing.** The references hold what the person
*meant*, tidied up. The dataset's own record of what was *said*, scored as if it were a
model, gets 8.97% wrong.

## The models

151 clips of the public Voice Arena split (CC BY-NC-4.0; no sound or text of it is stored
here). *Zero-edit* ignores line breaks. "Dev" and "held" are 76 and 75 clips; nothing was
tuned on the held ones. *After the pipeline* is `TidyTranscripts` from `main` at 69926a0.

| Model | WER, raw | Zero-edit, raw | WER, after the pipeline | Zero-edit, after | Dev / held WER, after |
|---|---:|---:|---:|---:|---:|
| `small.en` | 7.80% | 15 | 7.71% | 16 | 8.29 / 7.14% |
| **large-v3-turbo, 16-bit** | **7.05%** | 19 | **7.02%** | 19 | 7.18 / 6.87% |
| large-v3-turbo, 8-bit | 7.07% | 19 | 7.04% | 19 | 7.24 / 6.84% |
| large-v3 | 7.52% | 21 | 7.44% | 23 | 6.94 / 7.95% |
| distil-large-v3.5 | 8.48% | 18 | 8.45% | 19 | 8.80 / 8.10% |
| Parakeet TDT 0.6b v3 | 8.78% | 13 | 8.40% | 15 | 8.05 / 8.76% |
| Qwen3-ASR 0.6B, 8-bit | 10.94% | 12 | 10.19% | 14 | 10.09 / 10.29% |
| Qwen3-ASR 1.7B, 8-bit | 8.49% | 17 | 7.80% | 20 | 7.75 / 7.86% |
| *What was said* | 8.97% | 31 | 7.94% | 37 | 7.66 / 8.22% |
| *Wispr Flow (its saved run)* | 3.75% | 30 | | | |

Against 8-bit turbo, raw, `small.en` is 0.74 points worse (95% interval 0.08 to 1.38).
large-v3 is not reliably different (+0.45, -0.57 to +2.03).

## Speed and memory

Apple M4 Pro, 48 GB, macOS 27.3.1, mains power. **Somebody was using the Mac, so these
are rough.** They come from whisper.cpp 1.9.6 or MLX, not from Cadence's engine.

| Model | Weights | Time | Peak memory footprint |
|---|---:|---|---:|
| `small.en` | 488 MB | encoder 85 to 88 ms, 3.0 to 3.1 ms per token | 856 MB |
| turbo, 16-bit | 1,625 MB | encoder 483 ms, 2.3 ms per token | 2,052 MB |
| turbo, 8-bit | 874 MB | encoder 522 to 637 ms, 1.8 to 1.9 ms per token | 1,210 MB |
| large-v3 | 3,095 MB | encoder 541 ms, 13.3 ms per token | 3,821 MB |
| distil-large-v3.5 | 1,520 MB | encoder 595 ms, 1.6 ms per token | 1,901 MB |
| Parakeet v3 | 2,508 MB | whole clip, 3 to 20 s: 99 ms median, 239 ms p95 | 4,199 MB (MLX's own count) |
| Qwen3-ASR 0.6B, 8-bit | 1,006 MB | 223 / 404 ms | 2,923 MB (MLX's own count) |
| Qwen3-ASR 1.7B, 8-bit | 2,463 MB | 477 / 907 ms | 4,407 MB (MLX's own count) |

The footprints count the weights. Cadence's engine can read weights in place, which macOS
does not charge to the app, so its own figure would be lower. It has not been measured for
any model here except `small.en` (139 MB, on an M5).

**A shorter window does not rescue turbo.** On 44 dev clips of at most 14 seconds:

| Encoder window | Encoder time | WER, raw |
|---|---:|---:|
| 30 s, as today | 560 ms | 7.14% |
| 20 s | 317 ms | 30.95% |
| 15.4 s | 265 ms | 10.82% |

## Where the errors are

From [`gap.py`](../voicearena/gap.py), raw text, in points of WER. The split is rough, so
the parts do not add up to exactly the WER.

| | Numbers and symbols | Only needs deleting | Other: misheard or reworded | Delete-only limit |
|---|---:|---:|---:|---:|
| What was said | 6.51 | 2.24 | 0.48 | 3.71% |
| `small.en` | 2.61 | 1.89 | 3.35 | 3.75% |
| turbo, 8-bit | 2.67 | 1.94 | 2.52 | 2.88% |
| Qwen3-ASR 1.7B | 4.32 | 2.15 | 2.21 | 3.74% |
| Wispr Flow | 0.84 | 0.69 | 2.27 | 2.48% |

- **Numbers are the largest part of the lead over turbo**, about 1.8 points. An invented example:
  "nineteen oh five" where the reference has 1905.
- **Words to leave out** are about 1.2 points.
- **Hearing and rewording** are about 0.3 points for turbo, and 1.1 for `small.en`.
- **The delete-only limit** is what an editor could reach if it knew the answer and could
  only leave words out. For `small.en` it is 3.75%, which only ties with Wispr Flow. Going
  lower needs better number writing or fewer misheard words as well.

## Beams and prompts, on the dev clips only

8-bit turbo, WER after the pipeline. Plain turbo: 7.24%, 9 zero-edit.

| Setting | WER | Zero-edit |
|---|---:|---:|
| 5 beams | 7.60% | 9 |
| A prompt of 26 tech words and names | 7.39% | 7 |
| A prompt in tidy, formal English | 7.48% | 10 |

None helps, as [the accuracy lab](../accuracy-lab/README.md) found for `base.en`. The word
list did not help Qwen3-ASR 1.7B either (8.32%, against 7.75% without it).

## What ran

- The Whisper models: whisper.cpp 1.9.6 with Metal, one best guess, no retries, no text
  carried from window to window. This is close to the engine's rules but not the engine.
- Parakeet v3 and Qwen3-ASR: `mlx-audio`, with its own defaults.
- The accuracy lab's CPU port can now read turbo. For `base.en` and `small.en` its text,
  windows and step counts are the same as before the change on all 151 clips.
- **The port and whisper.cpp agree on turbo.** On the 24 clips run through both, each made 74
  errors in 781 words, and 22 clips had the same words. The port was not run on all 151: one
  clip took about two minutes on the Linux computer used.
- Wispr Flow's figures come from the text saved by its run on a virtual Mac on 2026-12-31.

## Not measured

- Any of this in Cadence's own engine, which refuses turbo today, or on an M5.
- Speed on a Mac that nobody is using, or with the weights read in place.
- Real microphones. Intervals treat clips as independent although speakers repeat.
