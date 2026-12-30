# Cadence plan

This is the working plan for the first version. [GOALS.md](GOALS.md) defines
success and [PRINCIPLES.md](PRINCIPLES.md) settles tradeoffs.

**Current step:** step 1, the speed test. It needs access to a Mac.

## What the first version does

1. The user opens Cadence. A short setup asks for Microphone and Accessibility
   access and downloads the English speech model.
2. In any app, they hold one key, speak for 3 to 20 seconds and let go.
3. A small floating pill shows Listening, Processing, then Inserted.
4. Clean, punctuated text appears at the cursor in under 500 ms.

If insertion fails, the text is waiting in local history.

## How it works

```
hold key -> record to a file -> release key -> turn speech into text
         -> tidy with fixed rules -> save to history -> insert at cursor
```

Cadence is one native Mac app, written in Swift and SwiftUI, with separate
modules for recording, transcription, cleanup, history and insertion. The speech
engine is a small separate program that starts for each dictation and then exits,
which keeps idle memory low.

## Decisions

| Decision | Reason |
|---|---|
| Apple silicon only, macOS 15 or later, English only | The engine requires it, and it keeps the first version small |
| Use `whisper.blood`, fixed at commit `504c2b633eeab9fbd8d55aac74b3d63343b93179` | It is days old, so an unreviewed update could break Cadence |
| Reach the engine through one small interface | We can replace it without changing the rest of the app |
| Default to the `base.en` model | Published figures suggest `small.en` misses the 500 ms limit |
| Tidy text with fixed rules in the standard mode | Rules take almost no time. They remove "um" and "uh" and fix basic punctuation and capitals |
| Put AI cleanup in an optional Polished mode, off by default | It probably cannot finish within 500 ms |
| Insert text through Accessibility; paste only where that is unsupported | This leaves the clipboard alone in most apps. When pasting, Cadence restores the clipboard straight afterwards |
| Save the recording until its transcript is safely stored | Principle 1 |
| No paid Apple Developer membership | Owner's decision. See the open decision below |
| Sign every release with the same free, self-made certificate | Intended to keep Accessibility permission across updates. Must be tested |

## Build order

### Step 1: speed test

Find out whether the 500 ms target is realistic before building any interface.

1. Build the engine at the fixed commit and run its own checks.
2. Time the engine alone on clips of about 3, 5, 10, 15 and 20 seconds, with
   both models.
3. Build a minimal test program that simulates releasing the key, finishes the
   recording, runs the engine, tidies the text and inserts it into a text field.
   Time it from key release until the text is readable in that field.
4. Repeat enough times to report the middle result and the 95th percentile, for
   both the first run and later runs.
5. Record the results as the baseline in `GOALS.md`.

**If 95% of clips finish in under 500 ms,** continue to step 2.
**If not,** find the slowest stage first. Options include loading the engine
while the user is still speaking, or trying `whisper.cpp`.

The test Mac is newer than many users' Macs. A pass there does not prove the
target is met on an M1, so results will always name the Mac used.

### Step 2: the dictation loop

Hotkey, recording, transcription, rules, history and insertion, with tests that
force failures. No onboarding yet.

### Step 3: the app around it

Menu bar item, floating pill, setup screens, model download and settings.

### Step 4: first release

Licence file, packaging, signing, install instructions, and the memory and
network checks.

### Step 5: Polished mode

Benchmark small local models, choose one that fits, then add the switch.

## Open decision: how people install Cadence

The intended command was
`brew install --cask --no-quarantine <username>/cadence/cadence`. It will not
work: Homebrew
[planned the removal of `--no-quarantine`](https://github.com/Homebrew/brew/issues/20755)
and later
[deleted the remaining code](https://github.com/Homebrew/brew/pull/23363).

Without a paid Apple membership, macOS blocks the app the first time it opens.
The user must allow it once in System Settings, under Privacy & Security.
Homebrew also needs a terminal, so those installs cannot count towards the 10
people in goal 5.

**Proposal:** offer a normal download as the main route, with pictures showing
the one-time approval, and keep the Homebrew tap for people who prefer it.
Current Homebrew code carries that approval over to updates signed by the same
identity. We still need to test that with a self-made certificate.

This must be settled before step 4. It does not block earlier steps.

## Risks

| Risk | What we do about it |
|---|---|
| The engine is new and has one author | Fix the version, keep it replaceable, run its tests ourselves |
| Speed varies between Macs | Name the Mac in every result and test an M1 before claiming support |
| Some apps reject inserted text | Fall back to pasting, then to history |
| A lost signing certificate would reset users' permissions | Keep a secure backup outside this repository |
