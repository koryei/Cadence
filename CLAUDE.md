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

Version 1.0.5 is the newest published version, a pre-release. The 2.0.0 release candidate is
put together and not released: [CHANGELOG.md](CHANGELOG.md) says what is in it and
[docs/RELEASING.md](docs/RELEASING.md) how it gets out. It uses `large-v3-turbo` in Default mode
and `base.en` in Ultra Fast mode. Its speed and memory on a real Mac are not fully measured.

The site and the one-line installer are in `site/`, and the brand is in
[site/brand/README.md](site/brand/README.md). Polished mode comes after version 1.

## Hard limits

- No network use after the one-time model download except the update check, which can
  be switched off. No telemetry.
- Under 500 ms from key release to inserted text in the standard mode.
- Under 50 MB of memory while idle, and under 1.8 GB at peak.
- No Electron or web wrapper, no Intel Macs, English only.
- Setup inside the app never needs a terminal.

## Working here

- Building and testing need a Mac with Apple silicon. Code written on another
  system is untested until it has run on one. Say so plainly.
- Routine work belongs on CI, not on the owner's Mac. Compilation, unit tests, static
  checks and disk-image packaging checks all run on GitHub Actions. The owner asked for
  this on 2026-12-30.
- Use the owner's Mac only for a quick, isolated bare-metal latency or memory
  measurement, and only once a pull request is completely green. A Mac inside a virtual
  machine cannot stand in for those numbers: no real Metal, no real audio path.
- Signing a real release is the one exception. It needs the certificate, which
  PLAN.md's risks keep offline and never on a build server. Everything up to that step
  is checked in CI with a throwaway certificate.
- Never run `scripts/run_desktop_tests.sh` on someone's own Mac. It types into other
  apps.
- Only Cadence belongs on the owner's Mac. Never install another dictation app there,
  not even to compare: measure rivals on a separate machine, or use published numbers.
  The owner said this plainly on 2026-12-30.
- Sign releases only with the existing certificate, as described in
  [docs/RELEASING.md](docs/RELEASING.md). A new one would reset users' permissions.
- Judge speed, memory and accuracy changes with `bench/perf.sh`, comparing both
  versions in one run. Only the full run's `held-out` clips count as a result.
- Name the Mac, macOS version and model with every performance result.
- Never commit recordings, speech models or the signing certificate.
- The engine is `whisper.blood`, fixed at the commit in `PLAN.md`. Review the
  changes before moving to a newer one.
