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

Measured on a public dictation split whose licence keeps results private, so the figures are not
here. What they led to:

- Parakeet v3 cannot reach the accuracy target, even with a perfect editor. large-v3-turbo can on
  paper, if a real editor wins most of what a perfect one would.
- Writing numbers and symbols the usual way has to be an allowed edit, or the target is out of reach.
- Small cleanup models that rewrite the text gained far too little, and without a guard several
  made it worse. Some answered a dictated request instead of copying it.

[`ceiling.py`](../bench/voicearena/ceiling.py) computes the perfect editor's limit and
[`cleanup_eval.py`](../bench/voicearena/cleanup_eval.py) tries a real model.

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
| About 1 s of speech left at release | Measured on the private split | **Often not** |
| Insertion in about 4 ms | Not measured | Unknown |

**Adding up a release**, all after a short rest: 1 s of speech in Parakeet (60) + 8 tokens from the
1.5B model (98) + insertion (4, the brief's figure) = **about 160 ms** (estimated from measured
parts). If Parakeet runs while the GPU is busy it takes about 47 instead of 82 for a 5 s clip, so the
chips slowing down at rest is part of the cost.

**When the overlap fails**, the whole text is written again: 355 ms for 41 tokens with the 1.5B
model, 672 with the 3B, 1,157 with the 4B. Longer dictations cost more.

### The overlap's risks

- **It breaks a rule we have.** [PLAN.md](../PLAN.md) says Cadence never joins separately transcribed
  pieces, because words can be lost at the joins. A draft always starts at the beginning. The overlap
  depends on joining. Without it, turbo must read the whole recording again after a late pause: 240 ms for
  13 s of speech by macrophone's figures (section 3), so 100 ms would hold only for short dictations.
- **Late corrections.** "Actually, make that Thursday" can change text that is already cleaned.
  The open sentence must stay uncommitted, and a correction must force a rewrite of it.
- **Cuts at pauses.** Cutting at shorter pauses leaves less to do at release, but risks cutting a
  word. Parakeet needs at least 0.3 s of sound, and heard half a second of "Send it now" as
  "Send it no".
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
breaks turbo, as measured earlier. A better idea, described by the open-source project
[macrophone](https://github.com/ethanclawsie/macrophone), is to encode silence once, keep the
result, and encode only the real sound against it.

**Its accuracy holds.** We tested it with our own code on the CPU port; no clip came back empty or looped.

**Its speed is not ours to claim yet.** The project reports 45 ms for a 1.1 s clip, 87 ms for 4.4 s,
and 64 to 111 ms from release to text while also working at pauses, on an M5 MacBook Pro. Nobody has
confirmed that, and we did not run it: it is a dictation app, and those stay off the owner's
Mac. It has no licence, so its code cannot be copied. The idea can.

## 4. Recommended design

1. **Turbo on the GPU** in Cadence's engine, silence kept, working at pauses while the key is held.
2. **Text rules** for numbers, symbols and corrections. They cost under 2 ms and have already
   helped turbo.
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
Step 9 matters because the present clips have been used for many choices and cannot separate very close
results.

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

## 7. How step 4 would work

**Solved in the app since** (`VoiceCheck.swift`; [PLAN.md](../PLAN.md) says how)**: turbo cannot tell that nobody spoke.** On silence and on generated room noise it wrote
"Thank you.", with a no-speech score of 0, in all 7 recordings we tried, with the full window and with the
real sound only. That is how the model behaves, also
[in OpenAI's own version](https://github.com/argmaxinc/argmax-oss-swift/pull/554). Cadence relies on that score
(`isPhantom` in `SpeechEngine.swift`) to drop such text, so **the guard does nothing with turbo**. Before
the app uses turbo, something else must decide whether anybody spoke, such as a small speech detector.
It must not drop a quiet voice.

Steps 2 and 3 are in the engine ([patches 0011 and 0012](../engine/README.md#what-we-changed)).
Step 4, working at pauses, is built too (2027-01-01), but not measured on a real Mac. This was the design.
What differs: the app hands the engine a file with just the clause, so the engine needed no new request. Pauses
of 0.3 s count, not 0.5 s. The engine's last timestamp is not checked. Instead the text on both sides of a cut is,
for numbers, corrections and unfinished sentences. [PLAN.md](../PLAN.md#how-it-works) has the rules as built.

**The idea.** While the key is held, every clause that ends in a real pause is transcribed at once.
At release only the clause still open is left, so the wait no longer depends on how long somebody spoke.

1. **The app decides where to cut, the engine only reads a range.** A new request,
   `clause ID FIRST LAST PATH`, transcribes samples FIRST to LAST of the recording that is still
   being written. The app already finds pauses for its drafts.
2. **Cut only in the middle of a real pause**, by the rule of patch 0009: at least 20 dB below the
   recording's average. Start with pauses of 0.5 s and try shorter ones later. Without a pause there
   is no cut, and the clause just gets longer.
3. **Every sample belongs to exactly one clause.** No overlap, so no word can come twice, and no gap,
   so none can be lost between two clauses.
4. **A clause is kept only if the engine is sure of it:** no token limit hit, no loop, and the
   last timestamp not past the cut. Otherwise it stays open and is transcribed again with the next one.
5. **At release**, the open clause is transcribed. If only silence followed the last cut, nothing is
   left to do. The text rules then run once over the joined text, so "actually, make that
   Thursday" still reaches back into an earlier clause. Nothing is typed before release, so
   nothing has to be taken back.
6. **When in doubt, the whole recording is transcribed**, as today. Principle 1 comes before speed.

**To find out on the way:** whether the last words of the clause before should be given to the decoder
as context, which may help capitals and full stops, or may make it repeat itself. And whether the
loudest point should be that of the clause or of the recording so far.

**Tests it needs before anyone uses it:** public clips joined with pauses of known length, each
transcribed whole and in clauses, with every lost or repeated word at a join counted; cuts forced into
the middle of a word, which must be refused; a release during a clause that is still running; and a
release right after a pause. It stops if p95 is over 100 ms or any word is lost.

## Not measured

- Turbo with the silence kept, on any Mac. This is the largest unknown.
- The word marker, in any form.
- Insertion, microphone and hotkey time. The whole pipeline joined together.
- Cleanup of text while it is still being spoken, and how often that has to be redone.
- Older Macs, and Macs with 8 GB.
- Cleanup models ran on a Linux computer. The speed tests used other files of the same models.
- The perfect editor's word lists are generous ("like" and "so" always count as fillers), so real limits
  are a little higher. Ranges treat clips as independent although speakers repeat.
