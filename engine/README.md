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

**`patches/0007-report-window-audio.patch`** says how much of each recording the engine
processes. Every result also carries:

| Field | Meaning |
|---|---|
| `audio_ms` | the audio the recording holds |
| `encoded_ms` | the audio the encoder was given for it, which is 30 seconds per window |
| `windows` | how many windows the recording needed |

So a four-word burst of 1.5 seconds reports `audio_ms: 1500` and `encoded_ms: 30000`. Nineteen
of those thirty seconds are silence, and the encoder runs over all of them because Whisper's
window is a fixed 30 seconds. Only the mel step already follows the audio: it computes the
frames that hold sound and nothing else.

**`patches/0008-trim-window.patch`** lets a session encode less, and guards the two things
that can go wrong when a window is short.

```sh
whisper_blood session MODEL --trim-ms 500
```

`--trim-ms N` keeps the audio the recording holds plus N milliseconds of silence. Without the
option the margin is the whole window, so nothing changes for anyone who does not ask for it.
With 500 ms, the 1.5-second burst above gives the encoder 2 seconds of audio instead of 30, or
100 positions instead of 1500.

- **The window always covers the audio.** The position count comes from the last 10 ms frame
  the recording holds, so a window can never be shorter than what was said. `--trim-ms 0` is
  the most aggressive setting, and even it covers the final sample.
- **Each window is trimmed on its own**, so the last section of a long recording is trimmed
  when it holds less audio, while full sections keep all 30 seconds. The `transcribe` command
  has no such option and always uses the whole window.
- **A doubtful answer is redone over the whole window.** When a trimmed window runs to the
  224-token limit, or its answer says speech went on after the audio the window was given, the
  same window is encoded again over all 30 seconds and decoded again. `retries` in the result
  counts how often that happened. The fallback can cost time; it cannot lose words.
- **Text can still change**, because a shorter window changes what the model sees. The
  comparison in [diagnostics/README.md](diagnostics/README.md#a-shorter-window) is what
  decides whether that happened. The option stays off until it reports every clip unchanged.

The existing commands give the same output as before, apart from the help text, which
now lists `session`. The engine still has no ability to use the network.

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

## Check it without your own Mac

Every pull request that changes this folder is built and tested on one of GitHub's Macs, by
[`.github/workflows/engine.yml`](../.github/workflows/engine.yml). The same check runs on any
Mac with Apple silicon. It downloads about 210 MB into the folder you name:

```sh
scripts/check_engine.sh /tmp/cadence-engine
```

It builds the engine, checks that it hears the right words in one recording, and runs the
session test above. It uses `tiny.en`, the smallest English model, and not the `base.en` that
Cadence uses. It does not measure speed or accuracy, or run the engine's own unit tests.

## Measure it

[diagnostics/README.md](diagnostics/README.md) explains how to build a separate copy of the
engine that reports where its time and memory go. It also holds a map of the engine's code
and a comparison with the original Whisper.

Its [shorter window](diagnostics/README.md#a-shorter-window) section covers `--compare`, which
runs every clip through the whole window and a trimmed one, prints what each cost, and fails if
one clip came back with different text.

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
