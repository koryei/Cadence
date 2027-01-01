# Spec summary for outside review: a local dictation pipeline on Apple silicon

## The product

A free, open-source Mac dictation app. Hold a key, speak English, release, and text appears at the cursor.
Everything runs on the Mac, with no network after a one-time model download.

**Targets:** word error rate (WER) under 3.75% on a 151-clip public dictation set, where the best
commercial rival scores 3.75%; under 100 ms from key release to text; about 22 MB when idle.
**Hard limits:** 500 ms from release to text; 1.8 GB peak memory; 50 MB idle; native code only.
**Faithfulness:** the app may leave out fillers, false starts and words the speaker took back, and fix
punctuation, capitals and the writing of numbers. It may never add or swap words, or lose a "not".

The references are the *intended, tidied* text. A perfect word-for-word transcript scores about 9% WER
raw and 7.3% after our text rules.

## The design under review

1. Speech recognition on the Neural Engine: Parakeet TDT 0.6b v3, or the Whisper large-v3-turbo encoder.
2. A 1.5B to 3B 4-bit language model on the GPU rewrites the text, with prompt-lookup speculative
   decoding, expected to accept 5 to 8 copied tokens per pass.
3. Overlap: at each pause while the key is held, transcribe and prefill the language model's cache, so that
   at release only about 1 s of sound and 6 to 10 tokens remain.
4. A deterministic guard compares the output with the transcript and undoes forbidden edits.
5. Unload everything when idle.

## Measured: accuracy

WER on the 151 clips, after deterministic text rules. "Limit" is an oracle editor that sees the reference
but may only make allowed edits.

| Speech model | WER now | Limit | 95% range |
|---|---:|---:|---:|
| Whisper large-v3-turbo, 8-bit | 6.18% | 3.00% | 2.22 to 3.86% |
| Whisper small.en | 6.75% | 3.75% | 2.92 to 4.67% |
| Parakeet TDT v3 | 7.70% | 4.07% | 2.78 to 5.80% |

Turbo's remaining errors, in points: fillers, repeats and corrections 1.88; written forms 1.31; other
words the reference leaves out 1.05; near-identical spellings 1.04; other wrong words 0.92. Only the first
two may be fixed. Allowing free deletion would lower the limit to 1.95%, and near-spelling swaps to 2.01%.

Real cleanup models on turbo's text (76 development clips, 5.77% before, strict prompt with five
examples, temperature 0):

| Model, 4-bit | No guard | Guarded |
|---|---:|---:|
| Qwen3.5 2B | 10.09% | 4.86% |
| Qwen3.5 4B | 6.49% | 4.98% |
| Gemma 4 E2B | 5.41% | 5.02% |
| Qwen2.5 3B | 6.97% | 5.11% |
| Qwen2.5 1.5B | 9.88% | 5.44% |

Over all 151 clips the 4B model goes from 6.18% to 5.09% with the guard.

A typical failure is answering a dictated request instead of copying it.

## Measured: speed and memory

Base M5 MacBook Air, 16 GB, macOS 27.4, median of 15 runs. "Rest" means after 3 s without work.

| Part | Back to back | After rest |
|---|---:|---:|
| Parakeet, Neural Engine, 1 s / 5 s / 20 s clip | 32 / 45 / 124 ms | 60 / 82 / 147 ms |
| Turbo encoder, Neural Engine, 30 s window | 310 ms | 318 ms |
| Turbo whole 5 s clip, Neural Engine | 491 ms | 526 ms |
| 1.5B model: 9 new prompt tokens, 8 written, n-gram lookup | | 98 ms |
| 3B model, the same | | 172 ms |
| 1.5B / 3B model: full 41-token copy, n-gram lookup | | 355 / 672 ms |

- N-gram lookup accepted 0.1 to 1.6 tokens per pass.
- First Neural Engine compile: Parakeet 11 to 25 s, turbo 72 to 118 s. Later loads: 0.1 s and 0.6 to 1.1 s.
- Memory charged to the process is small (59 to 626 MB). Weights held outside that figure: Parakeet
  468 MB, turbo 666 MB, 1.5B about 1.1 GB, 3B about 2.1 GB.
- Running both stages at once slowed speech recognition by about 15 to 20% and the language model by about 10%.
- Five minutes of steady use showed no slowdown from heat.
- In the 151 clips, speech since the last 0.3 s pause is 2.2 s at the median and 5.3 s at p90. It is under
  1 s in 28% of clips.

## Measured: a cheaper turbo encoder

Whisper encodes a fixed 30 s. We encoded pure silence once and kept each layer's attention keys and values. For a
clip, only frames with real sound are computed; they attend to their own keys and values plus the
stored silent ones. The spectrogram's peak is fixed so silence always has one value.

On 88 clips of at most 14 s, on a CPU: 144 word errors, against 144 with the full window, in 1,781 words. A plain shorter
window was much worse on the half we tried it on (10.8% against 7.1%). An outside project reports 64 to 111 ms from release to
text on a base M5 with this idea; we have not confirmed it.

## Our conclusion and alternative

The design as written misses both targets: about 160 ms at best, and no tested model wins enough accuracy.

1. Turbo on the GPU with stored silence, transcribing at pauses while the key is held.
2. More deterministic rules for written forms and corrections (under 2 ms).
3. A small *tagging* model that labels each word keep or leave-out in one pass, instead of a model that
   writes the text. It cannot add words or answer. Estimated 5 to 20 ms; untested, and needs training.

## Questions for the reviewer

1. Is a tagging model the right shape for disfluencies and self-corrections, and what size and base would you
   start from? What accuracy on corrections is realistic from synthetic data?
2. Where could stored silence break turbo: noisy rooms, quiet speech, clips near 30 s, several windows?
3. Is there a better way to spend about 100 ms than recognise, apply rules, tag?
4. Could several guesses from the speech model (n-best or word confidence) safely fix near-identical
   spellings without breaking the no-swapped-words rule?
5. How would you commit text at pauses so that a late correction never leaves wrong text behind?
6. With 151 clips, what test would show convincingly that we beat 3.75%?
7. What have we missed that would sink this plan?
