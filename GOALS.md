# Project goals

These goals say how we will know whether Cadence works. Each one has a number
to reach (the target) and a number that must not get worse on the way (the
guardrail). They are in priority order: when two conflict, the earlier one wins.

The project owner approved these goals on 2026-12-29. Changes to them need the
owner's approval. Unless stated otherwise, targets are due by **2027-03-29**.

"Not measured" below means exactly that. Published figures for the speech engine
are listed separately because they come from someone else's computer and cover
only part of the work.

## Project goals

### 1. Dictation feels instant

- **Metric:** time from releasing the key to the text appearing at the cursor,
  for English clips of 3 to 20 seconds, in the standard mode
- **Baseline (2026-12-30):** 98.8% under 500 ms with `base.en`, with a middle value
  of 232 ms and a 95th percentile of 376 ms. This is a stand-in for the app, on an
  M5 MacBook Air with macOS 27.4: the engine started after release and text went
  into the test's own window. It leaves out the microphone, the hotkey and other
  apps. First runs after installing took 520 to 1,193 ms.
- **Latest (2026-12-30):** 100% under 500 ms, with a middle value of 137 ms and a 95th
  percentile of 255 ms, over 72 dictations on the same Mac. This runs the app's own
  dictation code with clips played at speaking speed. It still leaves out the
  microphone, the hotkey and other apps
- **Target:** under 500 ms for at least 95% of clips
- **Guardrail:** word error rate (the share of words transcribed wrongly) stays at or
  below 7.31% on the 504-clip `held-out` set, and at or below 3.07% on its
  same-kind-of-clips (`test-clean`) subset, both with `base.en`. Those are the figures
  measured on 2026-12-30, so they are a ceiling to hold rather than a target to reach.
  **Legacy baseline: 3.25% on the old 24-clip set.** It is kept for comparison only
  and no longer decides anything: those clips were fewer, easier and all of one kind,
  which is why the same engine scores 3.07% on clean speech and 7.31% across speakers,
  accents and noise.
- **Method:** `SessionBench` for the app's own code and `bench/run_all.sh` for the
  original baseline, both explained in [bench/README.md](bench/README.md)

### 2. No spoken words are lost

- **Metric:** share of recordings that end up inserted or saved in local history
- **Latest (2026-12-30):** every forced-failure test passes on Linux and on a Mac. Real
  use has not been measured
- **Target:** 100%
- **Guardrail:** goal 1 is still met
- **Method:** automated tests that force the engine to crash, insertion to fail
  and the app to quit partway through. Run
  `swift test -c release`

### 3. Speech stays on the Mac

- **Metric:** network calls made after first-time setup, other than the update check
- **Latest (2026-12-30):** 24 of 24 test clips worked with the network blocked, on the
  M5 MacBook Air. The engine has no networking code, and the app's only networking
  code is the model download and the update check
- **Target:** 0
- **Guardrail:** the one-time model download still completes
- **Method:** check the built app for networking code, then dictate with the
  network blocked. `scripts/check_update.sh` shows what the update check sends, and
  that nothing is sent when it is switched off. Use `nm -u` on both
  programs, and `SessionBench` inside `sandbox-exec` with `network*` denied

Only two uses of the network are permitted: the model download during setup, and the
update check, which sends nothing about the person and can be switched off.

### 4. Cadence stays light

- **Metric:** memory while idle, peak memory while working, and idle CPU and GPU
  use, counting Cadence and every helper process it starts
- **Baseline (2026-12-30):** the engine alone peaks at 296 MB with `base.en` on the
  M5 MacBook Air. The app itself is not measured, idle or working
- **Latest (2026-12-30):** 22 MB idle on GitHub's Mac, and 22 MB on the M5 MacBook Air
  with the setup window open, before the windows had moving backgrounds, with almost no processor use. The peak is about
  318 MB: 296 MB for the engine plus the app's idle figure, not measured together
- **Target:** under 50 MB idle, under 1.8 GB peak, and about 0% idle CPU and GPU
- **Guardrail:** goal 1 is still met
- **Method:** `scripts/check_app.sh` on a build server, and `footprint` on the
  app and engine

### 5. People use it

- **Metric:** days per week the owner dictates, and the number of other people
  who install and run Cadence without using a terminal
- **Baseline:** 0 days and 0 people (there is no app yet, 2026-12-29)
- **Target:** 5 or more days a week for 4 weeks in a row, and 10 other people
- **Guardrail:** under 2% of insertions fall back to history, and no telemetry
- **Method:** counts from local history on the owner's Mac, and voluntary reports
  from other users

## Subsystem goals

### Polished mode → serves goal 5

An optional mode, off by default, that uses a local AI model to resolve
self-corrections and match the tone of the current app. It has its own time
limit so that goal 1 stays strict for the standard mode.

- **Metric:** time from key release to inserted text with Polished mode on
- **Baseline:** not measured
- **Target:** under 1.2 s, provisional until we benchmark models on a real Mac
- **Guardrail:** peak memory under 1.8 GB, and no added meaning (principle 3)
- **Method:** the goal 1 benchmark with Polished mode on

## Published engine figures

Reported by the author of
[whisper.blood](https://github.com/Heman10x-NGU/whisper.blood/tree/504c2b633eeab9fbd8d55aac74b3d63343b93179)
on an M4 MacBook Air with 16 GB of memory. We have not reproduced them, and they
leave out recording, cleanup and insertion.

| Measurement | `base.en` | `small.en` |
|---|---|---|
| 11-second clip, whole process | 0.225 s | not published |
| 30-second clip, average of three | about 0.46 s | about 1.05 s, on a busy machine |
| Peak memory on long recordings | 304 MB | 954 MB |
| Word error rate | 3.41% | not published |

## Met goals

None yet.
