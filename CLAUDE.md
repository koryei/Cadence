# Cadence: project context

Cadence is a free, open-source dictation app for Macs with Apple silicon. The
user holds a key, speaks English and lets go. The text appears at their cursor.
Speech is processed on the Mac.

## Read first

- [PRINCIPLES.md](PRINCIPLES.md): rules for tradeoffs, in priority order. Read it
  before proposing options. Only the owner approves changes.
- [GOALS.md](GOALS.md): targets, guardrails and how each is measured.
- [PLAN.md](PLAN.md): decisions, build order and open questions.

These files are the source of truth. Link to them instead of copying them.

## Status

As of 2026-12-30 the speed test is running and the first modules are being built.
There is no usable app yet. `PLAN.md` describes the modules and the contract between
the app and the speech engine.

## Hard limits

- No network use after the one-time model download, and no telemetry.
- Under 500 ms from key release to inserted text in the standard mode.
- Under 50 MB of memory while idle, and under 1.8 GB at peak.
- No Electron or web wrapper, no Intel Macs, English only.
- Setup inside the app never needs a terminal.

## Working here

- Building and testing need a Mac with Apple silicon. Code written on another
  system is untested until it has run on one. Say so plainly.
- Name the Mac, macOS version and model with every performance result.
- Never commit recordings, speech models or the signing certificate.
- The engine is `whisper.blood`, fixed at the commit in `PLAN.md`. Review the
  changes before moving to a newer one.
