# Is the Default mode blueprint for 2.0 sound? (2027-01-01)

**Verdict: not as written. Change the speech model and how cleanup works before building.**

- **Accuracy:** the private accuracy target is *possible on paper* with Whisper large-v3-turbo, and not with
  Parakeet v3. No cleanup model we tried gets close to it.
- **Speed:** the two-stage design does not reach 100 ms on an M5. The best measured parts add
  up to about 160 ms, with the weakest cleanup model. It does fit the existing 500 ms limit.
- **Idle memory:** about 22 MB is realistic, if each model lives in a helper that quits.
- **Best way forward:** turbo on the GPU, encoding only the real sound; better text rules; and
  a small model that *marks words to leave out* instead of writing the text again.

*Measured* means we ran it. *Estimated* means arithmetic or someone else's figure.

## 1. How accurate could it get?

Measured on the 151 Voice Arena clips (CC BY-NC-4.0; no sound or text of it is stored here),
from saved transcripts, after the text rules on `main` at 2b98ed2. Dev is 76 clips, held is 75.
The target's figure is kept private.

A "perfect guarded editor" sees the answer, but may only make the allowed edits: leave out
fillers, repeats and spoken corrections, and write numbers and symbols the usual way. It is a
limit, not a forecast. [`ceiling.py`](../bench/voicearena/ceiling.py) computes it.

| Speech model | Now | Perfect guarded editor | Dev / held | 95% range |
|---|---:|---:|---:|---:|
| **large-v3-turbo, 8-bit** | **6.18%** | **3.00%** | 2.61 / 3.39% | 2.22 to 3.86% |
| Qwen3-ASR 1.7B, 8-bit | 7.11% | 2.79% | 2.76 / 2.82% | 2.05 to 3.63% |
| `small.en` | 6.75% | 3.75% | 3.51 / 3.99% | 2.92 to 4.67% |
| large-v3 | 6.71% | 3.77% | 2.67 / 4.86% | 2.33 to 5.99% |
| Parakeet TDT v3 | 7.70% | 4.07% | 3.15 / 4.98% | 2.78 to 5.80% |

- **Parakeet v3 cannot get there**, even with a perfect editor.
- **`small.en` can only tie**, and only with a perfect editor.
- **Turbo has room, but not much.** A real editor must win 76% of what a perfect one wins, and
  89% on the held clips. Qwen3-ASR has a slightly lower limit but is slow: 477 ms per clip,
  measured earlier on an M4 Pro.
- **Number writing has to be allowed.** The brief lists fillers, false starts, corrections,
  punctuation and capitals. With only those, turbo's limit is 4.31% and the target is dead.

### What is still wrong, and what the guardrail forbids

Points of word error rate, turbo after today's text rules:

| Kind of error | Points | May the editor fix it? |
|---|---:|---|
| Fillers, repeats, spoken corrections | 1.88 | Yes |
| Numbers, symbols, joined words written differently | 1.31 | Yes, if the owner confirms it |
| Other words the reference leaves out | 1.05 | **No.** Said on purpose, not a named kind |
| A word spelled almost the same (names, endings) | 1.04 | **No.** It would change a word |
| Other misheard or reworded words | 0.92 | **No** |

So 3.00 points are out of bounds. This is why a word-for-word transcript also scores badly:
the references are tidied text, not a record of what was said.

### What real cleanup models do

Each model got the turbo text, a strict instruction and five invented examples, at temperature
0. The guard then undid every forbidden edit
([`cleanup_eval.py`](../bench/voicearena/cleanup_eval.py)). Dev clips, 5.77% before cleanup.
The target needs about 2 points; a perfect editor wins 3.16.

| Model (4-bit) | Without the guard | With the strict guard | Points won |
|---|---:|---:|---:|
| Qwen3.5 2B | 10.09% | 4.86% | 0.91 |
| Qwen3.5 4B | 6.49% | 4.98% | 0.79 |
| Gemma 4 E2B | 5.41% | 5.02% | 0.75 |
| Qwen2.5 3B | 6.97% | 5.11% | 0.66 |
| Qwen2.5 1.5B | 9.88% | 5.44% | 0.33 |

Qwen3.5 4B also ran on the held clips: 6.60% became 5.19%. **Over all 151 clips it goes from 6.18% to
5.09%**, about a third of what a perfect editor wins. The differences between the larger models are too
small to rank them. The only one fast enough to come near 100 ms, the 1.5B, gains least.

- **Without the guard, four of five models made the dev text worse.** The 4B helped on the held clips. Some answer a dictated request
  instead of copying it. With a first, plainer instruction, Qwen2.5 3B did this on 4 of its
  first 21 clips.
- The guard makes that harmless, but it cannot make a model find corrections it missed.
- The instruction was improved once on dev clips. More work could help; closing the rest of the
  gap by instructions alone looks unlikely. That is a judgement, not a measurement.

### Is the target reachable?

**Not with what we have today. Possible in principle with turbo**, if most correctable errors
are really corrected. Each relaxation lowers turbo's limit and makes the target easier:

| Option | Turbo's limit | What it costs |
|---|---:|---|
| Strict rules, number writing allowed | 3.00% | Nothing new |
| + leave out other unneeded words | 1.95% | Words said on purpose may vanish (principle 1) |
| + swap a word for a near-identical spelling | 2.01% | May change a name or a number of things |

A narrower form of the last one, only swapping to words in the person's own dictionary, is the
safest. Its effect is not measured.

## 2. Speed and memory on a real Mac

Measured on a MacBook Air (Mac17,3), Apple M5, 10 cores, 16 GB, macOS 27.4 (26D5036l), mains
power, nobody using it. Synthetic speech, 15 runs each. FluidAudio 0.18.8, argmax-oss-swift
1.2.0, llama.cpp b13880. Not Cadence's own engine. Times are medians in ms.

### The claims in the blueprint

| Claim | Measured | Holds? |
|---|---|---|
| Parakeet on the Neural Engine in 35 to 70 ms | 32 to 60 back to back (1 to 10 s clips); **60 to 100 after 3 s of rest**; 20 s clip 124 to 147 | Mostly, when warm |
| Turbo's encoder on the Neural Engine in the same range | **310** per window; 5 s clip 491 to 526 | **No** |
| 5 to 8 copied tokens per pass | **0.1 to 1.6** with n-gram lookup | **No** |
| Last 6 to 10 tokens in 35 to 40 ms | 1.5B: **98**; 3B: 172; 4B: 310 (8 tokens, after rest) | **No** |
| About 1 s of speech left at release | 28% of clips (pauses of 0.3 s), 43% (0.16 s) | **Often not** |
| Insertion in about 4 ms | Not measured | Unknown |

**Adding up a release**, all after a short rest: 1 s of speech in Parakeet (60) + 8 tokens from the
1.5B model (98) + insertion (4, the brief's figure) = **about 160 ms** (estimated from measured
parts). If Parakeet runs while the GPU is busy it takes about 47 instead of 82 for a 5 s clip, so the
chips slowing down at rest is part of the cost.

**When the overlap fails**, the whole text is written again: 355 ms for 41 tokens with the 1.5B
model, 672 with the 3B, 1,157 with the 4B. Longer dictations cost more: the median clip here is
29 words, and a quarter are over 62.

### The overlap's risks

- **It breaks a rule we have.** [PLAN.md](../PLAN.md) says Cadence never joins separately transcribed
  pieces, because words can be lost at the joins. A draft always starts at the beginning. The overlap
  depends on joining. Without it, turbo must read the whole recording again after a late pause: 240 ms for
  13 s of speech by macrophone's figures (section 3), so 100 ms would hold only for short dictations.
- **Late corrections.** "Actually, make that Thursday" can change text that is already cleaned.
  The open sentence must stay uncommitted, and a correction must force a rewrite of it. Clear
  correction phrases appear in 8 of 151 clips, once within the last 10 words, by a phrase list
  that misses some.
- **Cuts at pauses.** Speech after the last 0.3 s pause is 2.2 s in the middle, 5.3 s at p90. Cutting at
  shorter pauses leaves less, but risks cutting a word. Parakeet needs at least 0.3 s of sound, and
  heard half a second of "Send it now" as "Send it no".
- **Heat** is not a problem at this load: 61 dictations in 5 minutes, no drift (417 ms first
  and last).

### Memory

| Model | Charged to the app, peak | Held outside that figure |
|---|---:|---:|
| Parakeet v3 | 59 MB | 468 MB |
| Turbo on the Neural Engine, 632 MB build | 131 MB | 666 MB |
| Qwen2.5 1.5B | 254 MB | about 1,130 MB |
| Qwen2.5 3B | 293 MB | about 2,060 MB |
| Qwen3.5 4B | 626 MB | about 2,870 MB |

**How we count decides whether we pass.** Counting only what macOS charges to the app, all fit under
1.8 GB. Counting memory really held, Parakeet + 1.5B is near the limit (about 1.9 GB with the
charged part), and any 3B or 4B model is over. On an 8 GB Mac that is what people would feel.

**Idle:** releasing the models left 20 to 42 MB in the process. Quitting the helper gave everything
back, so the 22 MB goal needs the helper to quit, as today's engine does.

### First dictation

| | First time ever | Later, new process | Files out of memory |
|---|---:|---:|---:|
| Parakeet v3 | **11 to 25 s** | 0.10 s | 0.10 s |
| Turbo, Neural Engine, 632 MB build | **118 s** | 1.1 s | 1.2 s |
| Qwen2.5 1.5B | 0.65 s | 0.3 s | 0.55 s |
| Qwen3.5 4B | 1.2 s | 0.5 s | 1.1 s |

The Neural Engine's first-time build would have to run during setup, and may return after a macOS
update. We could not empty Apple's own cache, so "files out of memory" is a best case there.

## 3. A faster way to run turbo

Whisper always encodes 30 seconds, mostly silence after a short dictation. Simply shortening the window
breaks turbo (10.8% against 7.1%, measured earlier). A better idea, described by the open-source project
[macrophone](https://github.com/ethanclawsie/macrophone), is to encode silence once, keep the
result, and encode only the real sound against it.

**We tested its accuracy** with our own code on the CPU port, on clips of at most 14 seconds:

| Clips | Full window | Silence kept | Same words |
|---|---:|---:|---:|
| Dev (44) | 7.14% (66 errors) | 6.93% (64) | 36 of 44 |
| Held (44) | 9.10% (78) | 9.33% (80) | 39 of 44 |

No clip came back empty or looped. **Accuracy holds.**

**Its speed is not ours to claim yet.** The project reports 45 ms for a 1.1 s clip, 87 ms for 4.4 s,
and 64 to 111 ms from release to text while also working at pauses, on an M5 MacBook Pro. Nobody has
confirmed that, and we did not run it: it is a dictation app, and those stay off the owner's
Mac. It has no licence, so its code cannot be copied. The idea can.

## 4. Recommended design

1. **Turbo on the GPU** in Cadence's engine, silence kept, working at pauses while the key is held.
2. **Text rules** for numbers, symbols and corrections. They cost under 2 ms and have already
   taken turbo from 7.07% to 6.18%.
3. **A word marker, not a writer.** A small model labels each word *keep* or *leave out* in one
   pass. It cannot add a word or answer a question, and needs no token-by-token writing, which is
   what makes the present design slow. Estimated at 5 to 20 ms and 100 to 300 MB; **untested**.
   It needs training, which is paused: the owner would have to reopen it. About 4,100 invented
   training pairs already exist. A "not" may only go inside a clear correction.

Parakeet v3 stays a good choice for speed, but not for this accuracy target. It was also dropped for 2.0
earlier, after its v2 returned nothing for one clip.

## 5. Plan, one small pull request each

| # | Step | Stop if |
|---|---|---|
| 1 | This report and its two tools | |
| 2 | Turbo loads in the engine (new sound input, word list, 8-bit weights) | Text differs from the port beyond rounding |
| 3 | Silence kept, encode only real sound | p95 over 150 ms for 5 s clips on the M5, or worse accuracy |
| 4 | Work at pauses, redo the open sentence at release, **if joining is approved** | p95 over 100 ms, or any lost word |
| 5 | Written-form rules, from the error list | No gain on held clips |
| 6 | Word marker: a one-day trial on the CPU, **if training is approved** | Under 1 point won on dev |
| 7 | Marker in the app, with the guard and a time limit: too slow means plain text | Any dropped "not" in the tests |
| 8 | Default and Ultra Fast in Settings, models fetched at setup | |
| 9 | Final check on **new** clips, then 2.0 | Target not met |

**Steps 2 to 4 are the fastest useful prototype** and improve accuracy whatever happens with cleanup.
Step 9 matters because these 151 clips have been used for many choices, and because differences of a
few hundredths of a point cannot be seen with them.

## 6. The owner's decisions (2027-01-01)

Made after this report. They are recorded in [PLAN.md](../PLAN.md).

1. Numbers and symbols may be written as figures, with context guards.
2. A misheard word may be swapped only for an exact sound-alike from the personal dictionary or
   the words on screen.
3. Training a small keep/drop word marker is approved.
4. Default must insert text in under 100 ms after release.
5. Private working memory should stay around 100 to 150 MB at peak and about 22 MB idle. Model
   files read in place do not count toward the 1.8 GB limit.
6. Default may join clauses transcribed at pauses, with tests for lost or repeated words.

None of the speed or memory aims in 4 and 5 is proven for turbo yet.

## Not measured

- Turbo with the silence kept, on any Mac. This is the largest unknown.
- The word marker, in any form.
- Insertion, microphone and hotkey time. The whole pipeline joined together.
- Cleanup of text while it is still being spoken, and how often that has to be redone.
- Older Macs, and Macs with 8 GB.
- Cleanup models ran on a Linux computer. The speed tests used other files of the same models.
- The perfect editor's word lists are generous ("like" and "so" always count as fillers), so real limits
  are a little higher. Ranges treat clips as independent although speakers repeat.

A short version for outside reviewers is in
[DEFAULT_MODE_SPEC_SUMMARY.md](DEFAULT_MODE_SPEC_SUMMARY.md).
