# The speech engine

Cadence turns speech into text with
[whisper.blood](https://github.com/Heman10x-NGU/whisper.blood), a separate
open-source program that runs on the Mac's graphics chip (GPU). This folder holds
our changes to it and the tools to build and test it. The engine's own source code
is not stored here; the build script downloads it.

| | |
|---|---|
| Source | <https://github.com/Heman10x-NGU/whisper.blood> |
| Fixed commit | `504c2b633eeab9fbd8d55aac74b3d63343b93179` |
| Licence | MIT, copyright (c) 2026 Hemant. The full text is in the `LICENSE` file of the downloaded source and must be included with any copy of the engine we distribute |

## What we changed

**`patches/0001-session-mode.patch`** adds the command `whisper_blood session MODEL`.

Before, every transcription started a new program, which had to load the speech model
and prepare the GPU before it could begin. With `session`, the engine starts once, does
that work while the person is still speaking, and then transcribes as many recordings as
Cadence asks for. [PLAN.md](../PLAN.md) shows the messages the two programs exchange.

Details the plan does not cover:

- **Long recordings** are processed in several windows. `no_speech` is then the lowest
  value of any window, so one window with speech is enough to count as speech.
  `hit_limit` is true if any window hit the limit.
- **A recording under 10 milliseconds** gives empty text and a `no_speech` of 1.
- **Timings** in milliseconds are added to each result: `load_ms`, `mel_ms` (preparing
  the sound), `encode_ms`, `decode_ms` and `total_ms`.
- **Bad requests** get an error message and the session continues. The one exception is
  a request line longer than 1 MiB, which ends the session with exit code 1.
- **If Cadence stops listening** to the engine's output, the engine exits when it next
  tries to answer. While it is waiting for a request, it exits when its input closes.

**`patches/0002-release-model-file.patch`** closes the model file once the weights have been
copied. Before, it stayed open, and a second set of weights stayed in memory with it. macOS
does not charge those pages to the engine and may drop them, so the footprint does not change.

**`patches/0003-fit-caches.patch`** makes the caches for long recordings shrink again. They used
to keep the size of the longest recording of the session.

**`patches/0004-share-work-memory.patch`** lets the encoder's intermediate results share one
buffer of 17.6 MB with `base.en`. They used to have 14 buffers of 87.9 MB together, although
most are never needed at the same time. A table in `encoder.blood` shows what is where. The GPU
does the same jobs, with 4 more points per window where it finishes earlier jobs first.

**`patches/0005-share-mel-memory.patch`** lets the step before the encoder use that same buffer.
It used to make two new ones for every request, 9.4 MB together from 30 seconds of sound on.

**`patches/0006-prepared-weights.patch`** can keep the weights out of the engine's own memory.
`whisper_blood prepare MODEL PREPARED` saves them once, laid out as the GPU needs them, and
`whisper_blood session MODEL PREPARED` lets the GPU read that file in place. The app does this. Good to know:

- The file needs as much disk space as the model, 148 MB with `base.en`.
- It gets its name only once it is complete and equal to what was in memory, so a crash or a
  full disk leaves nothing half-finished. Running `prepare` again repairs a damaged file.
- If the file is missing, incomplete, or made from another model file or by another version,
  the engine copies the weights as before. The ready message says which: `"weights":"mapped"`
  or `"weights":"copied"`.
- The app keeps the file next to the model, in
  `~/Library/Application Support/Cadence/Models/`, under the model's name. It makes or checks it in
  the background a few seconds after Cadence starts, and never while an engine runs: a key press
  ends the preparation at once, and it is done later. Only the model in use and the one it
  replaces have such a file. Others are deleted, and nothing is written unless 1 GB would stay free.
- If an engine fails while using the file, the app deletes the file and starts the next engine
  without it, so that the dictation still gets its text. It tries again at the next launch.
  `PreparedWeights.swift` holds these rules.
- The weights still take 141 MB while the GPU uses them. But macOS may drop those pages when
  memory is short and read them again later, and the next engine can reuse them.

The existing commands give the same output as before, apart from the help text, which
now lists `session` and `prepare`. The engine still has no ability to use the network.

**`patches/0007-queue-next-step.patch`** stops the CPU from waiting between the decoder
steps of a window.

The decoder writes one token at a time, about 2 ms each. Until now every token was a
round trip: the CPU wrote the step's inputs and handed over the work, the GPU ran it, and
the CPU waited for the answer. The diagnostics build measures that waiting from handing
over to the CPU waking again, and on the M5 it is about a sixth of the step.

Now the GPU prepares the next step itself. A small new kernel, `advance` in `ops.metal`,
takes the token the GPU just chose, works out what may follow it, and writes the next
step's inputs. The step is already queued when the CPU comes to read the token, so the
GPU runs steps back to back. The rules `advance` keeps are those of `next_ranges` in
`token_rules.blood`; change both together, and the test below notices when they drift.

With one step queued ahead, a step costs the GPU's work rather than the GPU's work plus a
wait, so a window takes about a sixth less time to decode. It is not free: the CPU must
still prepare each step faster than the GPU runs it, which the queue hides but does not
remove.

Details worth knowing:

- **The text cannot change.** The kernels, their order and the numbers they compute are
  the same. The only difference is who writes the next step's inputs: the CPU before, the
  GPU now. `engine/test_decoder_kernels.py` checks that the two agree, bit for bit.
- **A window ends with one step too many.** The next step is queued before the current
  one is read, so at the end token a step has already been handed over. It costs about
  2 ms of GPU time after the answer is written, and is part of no timing the engine
  reports.
- **A window with several sections is unchanged.** The queue is used when a window has
  one row, which is every window of a recording under 60 seconds. Sections still take the
  old path, one step for all of them at once.
- **`decode_ms`** still ends when the answer is known, so the extra step above is not in
  it.

**`patches/0008-warm-request.patch`** adds the request `warm COUNT` to a session. It gives the
GPU about 0.6 ms of work for each count, 1 to 100, and has no answer. After three seconds
without work the GPU clocks down, and in our first measurements on the M5 a request then
took 20 to 40 ms longer. Small jobs while the key is held may avoid that. **The app does not send this
yet**, because whether it helps has not been measured. This does, in about a minute:

```sh
python3 engine/diagnostics/warm.py build/engine/whisper_blood MODEL.bin CLIP.wav
```

**`patches/0009-cut-only-in-pauses.patch`** changes where `session` cuts a long recording.

From one minute on, the engine splits a recording into up to eight parts and decodes them
side by side. It cuts at the quietest 200 ms near each even split, even when somebody is
talking right through that stretch, which can break a word in two. With this patch a cut
is kept only where it is at least 20 dB quieter than the recording's average, which is a
real pause. Otherwise the two parts stay together. Every word is then decoded in one
piece; a recording without any pause is slower, because it is decoded from start to end.
The `transcribe` command is unchanged.

**`patches/0010-stop-repetition-loops.patch`** stops a decoder that is stuck. A speech model
can write the same word or sentence again and again until it reaches its limit of 224 tokens.
The engine now stops a window once a word or short phrase has come 10 times in a row, or a
longer one 4 times, and reports `hit_limit`, because words after the loop may be missing. The
limits are far above deliberate repetition. Cadence's text rules then keep one copy. To run
the unit tests for this without a Mac, run `blood test --engine vm -k loop` in the patched
source.

**`patches/0011-large-v3-turbo.patch`** lets the engine load `large-v3-turbo`, the model the
app uses. Before, it took only the small English models.

- **What is different about the model:** it hears 128 pitch bands instead of 80, its rows are
  1,280 values wide, and it knows 100 languages. So its word list has other numbers, and the
  decoder must first be told "English, write down what is said". `Pieces` in
  `token_rules.blood` holds both sets of numbers. They come from OpenAI's published
  configuration of the model.
- **8-bit weights** (`Q8_0` files) work too, and halve the size of the model: 874 MB instead of
  1,625 MB. They stay 8-bit in memory. The GPU turns them into numbers as it reads them, in
  blocks of 32 that share one scale. This also works for the English models.
- **The English models keep their own kernels**, and the new ones are not even prepared for them, so
  that their engine starts no slower. Their prepared files stay valid too.

**`patches/0012-encode-real-sound.patch`** makes `large-v3-turbo` encode only the real sound.

Whisper always looks at 30 seconds. After a 5-second dictation, 25 of them are silence, and a
model this large spends most of its time on them. Just cutting the silence off breaks the
model. So the engine encodes 30 seconds of silence once and keeps what every layer made of it
(its "keys and values"). From then on it encodes the real sound and 0.16 seconds after it, and
wherever the sound looks at the silence behind it, it finds the kept values.

- **Where the silence is kept:** in the file from `prepare`, 276 MB behind the weights, and read in
  place like them. With 8-bit weights the file is about 1.15 GB. Without that file the session
  makes the silence when it starts, which takes time and 276 MB of its own memory.
- **Silence must always look the same**, or one kept copy would not fit every recording. Whisper
  measures loudness from the loudest point of a recording, so its silence differs each time. With
  this patch the loudest point is always moved to the same level, but never by more than 30 dB,
  so that the noise of an empty recording does not become a loud one.
- **Only for `large-v3-turbo`.** The English models encode the full window as before.
- **To compare the two ways**, `transcribe --full-window` encodes all 30 seconds.
- **The text is close to that of the full window, not the same.** On 126 held-out clips the CPU
  version made 2.53% word errors instead of 2.28%, which is within chance. The
  [accuracy lab](../bench/accuracy-lab/README.md#encoding-only-the-real-sound-2027-01-01) has the details.
- **`no_speech` is always close to 0 with this model**, even for silence, so it cannot be used to tell
  that nobody spoke. The app listens for a voice itself (`VoiceCheck.swift`).
- **Speed and memory are not measured on a real Mac yet.** By arithmetic the engine's own large
  buffers come to about 84 MB for one window: 46 MB of work memory, 31 MB for what the decoder
  listens to, and 7 MB of smaller ones. A session on GitHub's virtual Mac had a footprint of 93 MB,
  which is encouraging but proves nothing about a real one.

**`patches/0013-abandon-drafts.patch`** lets the engine give up work that nobody needs any more.

While the key is held, Cadence transcribes at every pause, in case the person is finished. If they
speak on, that draft is useless. But the engine does one thing at a time, so the transcription that
counts used to wait until the draft was done.

- **`draft ID PATH`** does the same as `transcribe ID PATH` and gives the same text. It is given up,
  with an error line, as soon as another line arrives. So send nothing while its answer is wanted.
- **`abandon`** is such a line. It asks for nothing itself and has no answer.
- **How fast it stops:** the GPU cannot stop work it has begun. So a draft hands over one encoder
  layer at a time, with one more waiting so that the GPU never pauses. An abandoned draft still
  finishes those two, or the decoder steps in the queue.
- **`transcribe` is unchanged:** it hands over the whole encoder at once, as before.
- **Speed on a real Mac is not measured yet.**

[The blueprint](../docs/DEFAULT_MODE_BLUEPRINT.md#7-how-step-4-would-work) says what comes next.

## Build it

You need git, a Mac with Apple silicon, Apple's Xcode or its command line tools, and
the [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22) compiler.
The script installs nothing. If something is missing, it says what.

```sh
engine/build.sh --blood /path/to/blood
```

The result is `build/engine/whisper_blood`, which git ignores. Leave out `--blood` if
the compiler is on your `PATH`. It is safe to run the script again. It recreates
`vendor/whisper.blood-patched` each time, so do not edit files there.

On any system, including Linux, this checks that the patches still apply and that the
code is valid, without building:

```sh
engine/build.sh --check --blood /path/to/blood
```

## Test it

The test runs a built engine, so it needs a Mac, a speech model and two different
recordings of speech (WAV, 16-bit, mono, 16 kHz):

```sh
python3 engine/test_session.py build/engine/whisper_blood MODEL.bin FIRST.wav SECOND.wav
```

A second test needs no Mac, no model and no GPU. It takes the decoder's kernels out of
the patched source, compiles them as C++, and runs every GPU thread of them on the CPU.
Then it decodes made-up windows twice and compares them: the tokens, their
probabilities, `no_speech`, and the inputs of every step.

```sh
engine/build.sh --check --blood /path/to/blood
python3 engine/test_decoder_kernels.py
```

This catches a mistake in the rules for what may follow a token, which is the part of
`patches/0007-queue-next-step.patch` that could change text. Six wrong versions of those
rules were tried against it. Five made it stop and name the window and step. The sixth
cannot be reached, because the engine stops at the end token. It says nothing about
speed, or about how Metal compiles and schedules a kernel.

A third test checks `large-v3-turbo`. It needs a Mac, the 8-bit model and the public speech that
the script below downloads:

```sh
python3 engine/test_turbo.py build/engine/whisper_blood ggml-large-v3-turbo-q8_0.bin jfk.wav
```

It compares the engine with the answers of our separate CPU version in
[`bench/accuracy-lab`](../bench/accuracy-lab/README.md), which are stored in
`expected_turbo.json`: every token must be the same, and the engine must be about as sure of them.
It does this for full windows and for the real sound only, and it reads the prepared file in place.

## Check it without your own Mac

Every pull request that changes this folder is built and tested on one of GitHub's Macs, by
[`.github/workflows/engine.yml`](../.github/workflows/engine.yml). The same check runs on any
Mac with Apple silicon. It downloads about 210 MB into the folder you name:

```sh
scripts/check_engine.sh /tmp/cadence-engine
```

Add `turbo` at the end to check `large-v3-turbo` instead, which downloads another 870 MB.
Without it, the script builds the engine, checks that it hears the right words in one recording, and runs the
session test above. It uses `tiny.en`, the smallest English model, and not the `base.en` that
Cadence uses. It does not measure speed or accuracy, or run the engine's own unit tests.

## Measure it

[diagnostics/README.md](diagnostics/README.md) explains how to build a separate copy of the
engine that reports where its time and memory go. It also holds a map of the engine's code
and a comparison with the original Whisper.

## Results on a real Mac

Measured on 2026-12-30 on an M5 MacBook Air with 16 GB and macOS 27.4, on mains
power. The time runs from a pretend key release, after the engine has waited as long
as the clip lasts, until the text comes back. Recording, cleanup and insertion are
not included.

| Model | Original engine, typical / 95% within | With `session` | Runs |
|---|---|---|---|
| `base.en` | 217 / 267 ms | **149 / 210 ms** | 72 |
| `small.en` | 468 / 590 ms | **381 / 508 ms** | 24 |

- **Same text:** all 24 test clips gave identical text and tokens with both models.
- **Ready in time:** the engine was ready 116 ms after starting with `base.en`. The
  shortest clip lasts 3 seconds.
- **Memory:** 298 MB at most with `base.en`, and 348 MB with 100-second recordings.
- **Checks:** all 8 session tests passed with each model, as did the engine's own 23
  unit tests and 9 no-network checks.

First use after installing and other Macs have not been measured with `session`.
