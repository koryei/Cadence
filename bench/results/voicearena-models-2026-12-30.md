# Would another speech model fix the misheard words? (2026-12-30)

**Short answer: partly, and it depends on the speech.**

- **Voice Arena (dictation):** no model tried fixes most of them. `base.en` got words
  wrong on 118 of its 144 failed clips; the others still did on about 100 to 105.
  `small.en` and Parakeet TDT v2 lower the word error rate from 10.3% to about 8%.
- **LibriSpeech (audiobook reading):** Parakeet lowers it from 7.31% to about 2%,
  and `small.en` to 4.85%.
- **A warning about Parakeet v2:** in two of its setups it returned no text at all
  for one 23.6-second clip, which would break principle 1 (never lose words).

## What was run, and what these numbers are not

- The 151 clips of the public
  [Voice Arena Dictation Dataset](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset)
  (CC BY-NC-4.0; no audio or text of it is stored here), scored with the same code
  as the [baseline](voicearena-2026-12-30.md). The baseline reproduced exactly:
  7 of 151 exact, 10.3% word error rate.
- Everything ran on the CPU of one Linux x86_64 computer (Intel i5-14500).
  **No Mac was used. The memory figures do not stand in for a Mac's**, where Metal
  or Core ML hold memory differently. No timings are reported: the computer was busy
  with other work.
- `port-` runs use the [accuracy lab](../accuracy-lab/README.md)'s copy of the
  engine's rules. `cpp-` and `pk2-ggml` runs use whisper.cpp v1.9.6 (Whisper with
  one best guess, no retries). `pk2-onnx`, `pku` and `moonshine` use ONNX Runtime
  or Moonshine's own runtime. None of them is the app.

## Voice Arena, 151 clips

*Exact ZER* (Zero Edit Rate) is the share of clips that match the reference
character for character. *Formatting-only ceiling* is an estimate of what exact ZER
could reach if only punctuation, capitals and numbers were fixed. *WER* is the share
of words wrong, missing or extra. *Peak RSS* is the most memory the process used;
ONNX and Moonshine rows include Python. `pk2` is Parakeet TDT 0.6b v2, `pku` is
Parakeet Unified EN 0.6b.

| Run | Exact ZER | Ignoring line breaks | Formatting-only ceiling | WER | WER change from port-base.en, points (95%) | No word errors | Looped / empty | Weights | Peak RSS (Linux) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| port-base.en (baseline) | 4.6% | 8.6% | 18.5% | 10.3% | – | 20.5% | 1 / 0 | 148 MB | not measured |
| cpp-base.en | 6.0% | 9.3% | 17.9% | 9.6% | -0.7 (-1.8 to 0.0) | 18.5% | 0 / 0 | 148 MB | 242 MB |
| cpp-base.en-q8_0 | 5.3% | 8.6% | 17.2% | 9.6% | -0.7 (-1.8 to +0.1) | 17.9% | 0 / 0 | 82 MB | 191 MB |
| cpp-base.en-q5_1 | 6.0% | 7.9% | 17.2% | 9.5% | -0.8 (-1.9 to 0.0) | 17.9% | 0 / 0 | 60 MB | 177 MB |
| port-small.en | 4.6% | 9.9% | 26.5% | 8.3% | -2.0 (-3.3 to -1.0) | 27.2% | 0 / 0 | 488 MB | not measured |
| cpp-small.en | 4.0% | 9.9% | 26.5% | 7.8% | -2.5 (-3.8 to -1.5) | 26.5% | 0 / 0 | 488 MB | 654 MB |
| cpp-small.en-q8_0 | 4.6% | 9.9% | 26.5% | 7.6% | -2.7 (-3.9 to -1.6) | 26.5% | 0 / 0 | 264 MB | 440 MB |
| cpp-small.en-q5_1 | 5.3% | 8.6% | 24.5% | 7.9% | -2.4 (-3.6 to -1.4) | 25.2% | 0 / 0 | 190 MB | 367 MB |
| cpp-distil-small.en | 6.0% | 8.6% | 19.9% | 12.8% | +2.5 (+0.5 to +4.5) | 20.5% | 0 / 0 | 336 MB | 461 MB |
| cpp-distil-small.en-q8_0 | 6.0% | 8.6% | 18.5% | 12.9% | +2.6 (+0.6 to +4.5) | 19.2% | 0 / 0 | 184 MB | 315 MB |
| pk2-ggml-f16 | 9.3% | 10.6% | 27.8% | 8.3% | -2.0 (-4.2 to +0.6) | 27.8% | 0 / 1 | 1,237 MB | 1,804 MB |
| pk2-ggml-q8 | 9.9% | 11.3% | 28.5% | 8.4% | -2.0 (-4.1 to +0.7) | 27.8% | 0 / 1 | 659 MB | 1,278 MB |
| pk2-ggml-q5 | 10.6% | 11.9% | 27.8% | 8.5% | -1.9 (-4.1 to +0.8) | 27.8% | 1 / 1 | 427 MB | 1,058 MB |
| pk2-onnx-fp32 | 9.3% | 10.6% | 28.5% | 8.3% | -2.1 (-4.2 to +0.6) | 27.8% | 0 / 1 | 2,516 MB | 4,177 MB |
| pk2-onnx-int8 | 8.6% | 9.9% | 27.2% | 8.4% | -2.0 (-4.0 to +0.5) | 26.5% | 0 / 0 | 646 MB | 2,688 MB |
| pku-onnx-fp32 | 3.3% | 4.6% | 27.2% | 9.8% | -0.5 (-2.1 to +0.9) | 26.5% | 0 / 0 | 2,515 MB | 4,115 MB |
| pku-onnx-int8 | 3.3% | 4.6% | 27.8% | 9.8% | -0.6 (-2.1 to +0.8) | 27.2% | 0 / 0 | 663 MB | 2,642 MB |
| moonshine-medium | 6.0% | 6.0% | 16.6% | 12.0% | +1.7 (+0.2 to +3.2) | 17.2% | 0 / 0 | 269 MB | 942 MB |

### Reading it

- **Exact ZER rests on very few clips** (5 to 16 of 151). Against the baseline,
  Parakeet v2 q8 gained 9 exact clips and lost 1 (p = 0.02), and int8 gained 7 and
  lost 1 (p = 0.07). `small.en` gained 2 and lost 2. With this many runs compared,
  treat even the first as a hint.
- **`small.en` and Parakeet v2 are level on words.** On the same clips, Parakeet v2
  q8 and `port-small.en` differ by 0.1 points (-1.4 to +2.5).
- **Parakeet's gain is in how it writes.** It breaks paragraphs where the reference
  does not far less often: that was the cause of 6 failures, against 20 for
  `base.en` and 24 for `small.en`. Part of this is how each run joins its pieces:
  Whisper's go on separate lines, as in the baseline, and Moonshine's are joined
  with spaces.
- **The empty clip** is the same one (`dict_0505`) for Parakeet v2 in both
  whisper.cpp and 32-bit ONNX. The 8-bit ONNX run did return text for it.
- **Quantised weights** (smaller, rounded numbers: q8, q5, int8) changed accuracy
  very little.

### Why the failures happened

The first matching cause for each failed clip, by the baseline's rules.

| Run | Wrong words | Paragraph breaks | Self-correction kept | Other |
|---|---:|---:|---:|---:|
| port-base.en | 118 | 20 | 2 | 4 |
| port-small.en | 105 | 24 | 5 | 10 |
| pk2-ggml-q8 | 102 | 6 | 4 | 24 |
| pk2-onnx-fp32 | 100 | 7 | 6 | 24 |
| pku-onnx-int8 | 105 | 8 | 4 | 29 |

## LibriSpeech held-out, 252 clips

The half of the 504-clip set that counts as a result. Its references have no
capitals or punctuation, so only words are scored.

| Run | WER | WER change from port-base.en, points (95%) | Clips better / worse | Lost clips | Peak RSS (Linux) |
|---|---:|---:|---:|---:|---:|
| port-base.en (today's 7.31%) | 7.31% | – | – | 0 | not measured |
| cpp-base.en | 7.18% | -0.1 (-0.5 to +0.3) | 22 / 17 | 0 | 242 MB |
| cpp-small.en | 4.85% | -2.5 (-3.3 to -1.7) | 75 / 14 | 0 | 635 MB |
| pk2-ggml-q8 | 1.98% | -5.3 (-6.6 to -4.2) | 109 / 6 | 0 | 817 MB |
| pk2-onnx-int8 | 2.04% | -5.3 (-6.5 to -4.1) | 110 / 8 | 0 | 1,411 MB |
| pku-onnx-int8 | 1.96% | -5.3 (-6.6 to -4.2) | 110 / 5 | 0 | 1,137 MB |

- **Why Parakeet gains so much more here than on Voice Arena is not known.** One
  guess was that Voice Arena scores the *intended* text (self-corrections applied).
  Scoring against the words actually spoken changes little: `port-base.en` 10.1%,
  `port-small.en` 7.7%, both Parakeet v2 runs about 8.1% and Unified 8.0%.
  LibriSpeech is read aloud from books, so it says less about dictation.
- **Memory grows with clip length.** Parakeet v2 q8 peaked at 817 MB on these clips
  and 1,278 MB on Voice Arena's.
- The port's `small.en` was not run here.

## What it would take on Apple silicon

Nothing in this section was measured here. Speed and memory on a Mac are unknown
unless a source is named, and a source's figure is not ours.

| Model | What it takes | Licence | Published evidence |
|---|---|---|---|
| `base.en` | Shipped today | MIT | [GOALS.md](../../GOALS.md) |
| `small.en` | **The least work.** `whisper.blood` already loads the unmodified 16-bit file | MIT | [whisper.blood](https://github.com/Heman10x-NGU/whisper.blood): 954 MB peak on long recordings, about 1.05 s for a 30 s clip on a busy M4 |
| Quantised `base.en` / `small.en` | New Metal code in the engine, which refuses anything but 16-bit weights; or a change of engine to whisper.cpp | MIT | Engine source, `src/model.blood` |
| `distil-small.en` | May load (same design, fewer decoder layers); never tried. Not worth trying, as it was less accurate than `base.en` here | MIT | [Model card](https://huggingface.co/distil-whisper/distil-small.en) |
| `large-v3-turbo` | The engine refuses it (multilingual, a different sound input). Needs engine work, or WhisperKit (Core ML) or whisper.cpp (Metal) | MIT | A [third-party card](https://huggingface.co/free-palestine/ivrit-ai-whisper-large-v3-turbo-coreml) reports 889 MB peak for WhisperKit's 632 MB build, a preliminary figure for a fine-tune |
| Parakeet TDT v2 | A second engine: not a Whisper model. [FluidAudio](https://github.com/FluidInference/FluidAudio) (Swift, Core ML, macOS 14+, Apache-2.0), or whisper.cpp's `libparakeet` (Metal) | Model CC BY 4.0 | [Core ML card](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml): about 800 MB peak, about 110 times faster than speech on an M4 Pro |
| Parakeet Unified EN | As above, through FluidAudio | The NVIDIA card says NVIDIA Open Model License; the [Core ML card](https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml) says CC BY 4.0. Settle this before shipping | FluidAudio reports 143 times faster than speech; no memory figure |
| Moonshine medium | [Its Swift package](https://github.com/moonshine-ai/moonshine-swift) (macOS 13+, ready-built library) | MIT | No Apple memory or speed figure found. Less accurate than `base.en` here |

Two limits bear on any change. The 2.0 target is 200 MB of peak memory, which none
of the larger models' published or measured figures meets, and the owner decided on
2026-12-30 that 2.0 gets no bigger model ([PLAN.md](../../PLAN.md)). Parakeet's
LibriSpeech result is large enough to be worth showing the owner, but reopening that
decision is theirs. The next step would be its memory, speed and accuracy on a Mac.

## Not measured

- `large-v3-turbo`, in any size: by far the slowest on a CPU, and cut for time.
- Parakeet Unified's streaming modes, Moonshine's smaller sizes, and other models.
- Anything on a Mac, the app's own tidying, or the microphone.
- Intervals treat clips as independent although speakers repeat, so they are a
  little narrow.

## Run it again

[`setup.sh`](../voicearena/compare/setup.sh) fetches the pinned models and
[`run.sh`](../voicearena/compare/run.sh) runs them. The figures above came from the
same Python scripts driven by hand-written queues, because the runs were stopped and
resumed several times; `run.sh` itself has not been run from start to finish.
