# Cadence plan

This is the working plan for the first version. [GOALS.md](GOALS.md) defines
success and [PRINCIPLES.md](PRINCIPLES.md) settles tradeoffs.

**Current step:** step 4. Version 1.0.5 is published as a pre-release. The 2.0.0 release
candidate is put together and **not released**; [CHANGELOG.md](CHANGELOG.md) says what is in
it. **There are no
more releases until 2.0**, which ships everything bundled and is the first verified
release. That is the owner's decision of 2026-12-31.

## What the first version does

1. The user opens Cadence. A short setup asks for Microphone and Accessibility
   access and downloads the English speech model.
2. In any app, they hold one key, speak for 3 to 20 seconds and let go. For longer
   dictation they can switch recording on and off instead.
3. A small floating pill shows Listening, Processing, then Inserted.
4. Clean, punctuated text appears at the cursor in under 500 ms.

If insertion fails, the text is waiting in local history. People can also teach
Cadence names and special terms (a personal dictionary) and short phrases that
expand into longer text (snippets).

## How it works

```
press key   -> start recording to a file, start the speech engine
pause       -> transcribe the sound since the last cut
speaks on   -> at the next pause, transcribe both sides of that cut in one piece,
               until the piece is 10 s long. Then it is a finished clause
release key -> nothing to do if only silence followed the last piece,
               otherwise cut at the last good pause and transcribe what follows
            -> join the clauses, or transcribe the whole recording if in doubt
            -> tidy with fixed rules -> save to history -> insert at cursor
```

**Joining clauses is switched off for 2.0** (owner, 2027-01-02). On an M5 it did not meet the
speed targets and once typed words nobody said. The app sets no `clauseRules`, so every
piece covers the recording from its beginning, in both modes. Once more is said, such a
piece is useless, and the engine is told to abandon it. The code for joining stays for now. What
follows describes joining as it was built, for `large-v3-turbo` only, by the owner's decision of 2027-01-01. With
`base.en`, every piece still covers the recording from its very beginning. Words can be lost
at a join, so these rules guard it (`Clauses.swift` and `ClauseJoin.swift`):

- **Cut only in a real pause:** at least 0.3 s, and its last 200 ms at least 20 dB below the
  recording's average. Every sound belongs to exactly one clause. Only certain silence at the
  start of a clause is left out.
- **Keep a clause only if nothing is odd about it:** it has words, not too many for its
  length, no loop, no stock phrase without a voice, no five words in a row that come twice, and its
  sentence is finished. At a pause in mid-sentence, turbo once made up the rest from an earlier sentence.
- **Never cut where the meaning may span the pause:** next to a number, before "wait, no" or
  "actually", after "the" or a comma, before "and", or next to a word said twice. Both sides
  are then transcribed again in one piece. A clause with under 0.5 s of speech is too.
- **As few cuts as possible.** The model mishears more when it gets less of a sentence. While the
  key is held there is time to transcribe the sentence so far again, so most dictations under
  10 s get a single cut, at the last good pause.
- **The text rules run once, over the joined text**, so lists and corrections still work.
- **At the release, any doubt or failure leads to the whole recording.** That costs the time
  of the last clause on top, and never a word.

Inside one request, the engine splits a recording of a minute or more into parts and
decodes them side by side. It may only cut in a real pause
(`engine/patches/0009-cut-only-in-pauses.patch`), so that no word is cut in two.

**Live Stream Mode is the exception.** Tapping the key twice types each phrase while the
person is still speaking, so the pieces have to be joined:

```
tap twice          -> keep recording to the same file
pause of 0.7 s     -> transcribe the sound since the last cut -> tidy -> save to history
                      -> type it after what is already there
tap, or 30 s quiet -> type the last phrase, then delete the recording
```

- Every sound belongs to exactly one phrase. The recording is kept until all of it is
  text, so a failed phrase or a crash can be repaired from History.
- What was typed is never changed. If a phrase cannot be typed, the ones after it wait.
- Phrases only go into the app the session started in.
- The pause was chosen by measurement.
  The 30 seconds were not: they leave time to think before words could be lost.

### Dropped audio files

An `.m4a`, `.mp3` or `.wav` file dropped on the menu bar icon is converted to the engine's
WAV format a piece at a time, transcribed in one request, tidied, saved to History and
copied to the clipboard. Decisions:

- **Dictation goes first.** A key press stops the file's engine, and the file is started
  over afterwards. This costs time on the file and never on dictation.
- **The floating pill is the banner**, so no notification permission is needed.
- **Four hours at most**, because the engine's memory grows by about 115 MB an hour.
- **How fast it is has not been measured.** The engine's author reports 24 minutes of
  speech in 6.4 s on an M4 Air. Do not quote a figure for Cadence until we have one.

Cadence is one native Mac app, written in Swift and SwiftUI, with these modules:

| Module | Job | Runs its tests on |
|---|---|---|
| `CadenceCleanup` | Fixed tidying rules, dictionary and snippets | Linux and Mac |
| `CadenceCore` | The dictation steps, Live Stream Mode, recording files, silence detection, draft decisions, engine connection and history | Linux and Mac |
| `CadenceMac` | Microphone, hotkey, text insertion, permissions, model download and updates | Mac |
| `Cadence` | Menu bar, floating pill, settings and setup screens | Mac |

`CadenceCore` knows the Mac-only parts only through small interfaces, so its tests
can replace the microphone, engine and cursor with stand-ins.

### The speech engine

The engine is a separate program. It starts when the key is pressed and exits when
the dictation ends, so no model stays in memory while Cadence is idle. Our changes
to it are kept as patch files in `engine/`, applied to the fixed commit below.

The app talks to it over standard input and output, one line at a time:

```
whisper_blood session MODEL
  engine: {"event":"ready"}
  app:    transcribe 1 /path/to/recording.wav
  engine: {"event":"result","id":1,"text":"...","no_speech":0.02,"hit_limit":false}
  engine: {"event":"error","id":1,"message":"..."}     (instead of a result)
  app:    draft 2 /path/to/recording.wav     (the same, but given up at the next line)
  app:    abandon                            (such a line; it has no answer)
```

When its input closes, including when the app crashes, the engine exits.

The app also names a prepared copy of the model, which the engine reads in place to use
less memory (`whisper_blood session MODEL PREPARED`). A missing or unsuitable copy means
that the model is loaded as usual. `PreparedWeights.swift` makes the copy in the
background, and [engine/README.md](engine/README.md) says where it is and when it is
renewed.

**When nobody spoke.** `large-v3-turbo` writes "Thank you." for silence and noise and is sure
of it. So if the whole answer is one of a few such stock phrases, Cadence looks for a voice in
the recording itself (`VoiceCheck.swift`), by its pitch and not its loudness. Without a voice
nothing is typed and the recording stays in History. Any other text is typed without that
check, so quiet and whispered words still arrive. Two known limits: a whispered "Thank you"
alone is only in History, and a cough or hum can pass for a voice. In Live Stream Mode, typing goes on
after such a phrase and the recording is kept.

The pitch has to hold over 150 ms of sound, where 110 ms used to be enough. That halves how
often a short noise passes (29% to 16% of 360 one-second clips from ESC-50), but it also leaves
out more of the very short words. Of 277 stock phrases cut out of read sentences, 32% are missed
instead of 18%, and 55% instead of 30% when the voice is only 8 dB above the room. That only
matters when such a phrase is all that was said, and the recording is then in History.

**Quiet and whispered speech.** Recordings are not made louder first. That was measured on
2027-01-01 and does not help: turbo already moves every recording to one level, and it is turbo
itself that hears quiet speech better than `base.en` did. In Live Stream Mode, soft sounds right
after speech no longer end a phrase, which halves the cuts in mid-speech. They never start one, or faint music
would be typed. Figures: [the accuracy lab](bench/accuracy-lab/README.md#quiet-and-whispered-speech-2027-01-01).

**When the microphone starts late.** macOS needs up to half a second to switch AirPods from
playing to recording, and delivers nothing or perfect digital silence until then. The pill says
"Getting ready" and turns to the moving bars with the first real sound. If less than 150 ms of
real sound arrived before the key was let go, the engine is not asked, nothing is typed, and the
pill says that the microphone wasn't ready. The microphone is never kept open between dictations
to avoid this wait.

## Decisions

| Decision | Reason |
|---|---|
| Apple silicon only, macOS 15 or later, English only | The engine requires it, and it keeps the first version small |
| Use `whisper.blood`, fixed at commit `504c2b633eeab9fbd8d55aac74b3d63343b93179` | It is days old, so an unreviewed update could break Cadence |
| Reach the engine through one small interface | We can replace it without changing the rest of the app |
| Default mode uses `large-v3-turbo` with 8-bit weights; Ultra Fast uses `base.en`, which versions up to 1.0.5 used | Turbo makes far fewer mistakes; `base.en` is much quicker. Neither mode's speed and memory are fully measured on a real Mac |
| While the chosen mode's model is not ready, the other mode's serves if it is there. Somebody updating keeps dictating with `base.en` until turbo is downloaded and prepared; it also steps in if turbo fails | Nobody should have to wait for 874 MB, or be left without dictation |
| The new model downloads by itself only if **Update automatically** is on, and never over a phone's connection. Otherwise the menu offers it | With that switch off, Cadence promises not to use the network |
| Tidy text with fixed rules in the standard mode | Rules take almost no time. They remove "um" and "uh" and fix basic punctuation and capitals |
| Put AI cleanup in an optional Polished mode, off by default | It probably cannot finish within 500 ms |
| Insert text through Accessibility; paste only where that is unsupported | This leaves the clipboard alone in most apps. When pasting, Cadence restores the clipboard once the app has read the text |
| Save the recording until its transcript is safely stored | Principle 1 |
| A key press while the last text is still being prepared starts recording at once. Its engine and its text wait until the one before is done | Version 1 ignored that press, so everything said was lost. Waiting keeps the texts in order and never needs two engines in memory |
| Start the engine at key press and transcribe during pauses | A source study found that loading and transcribing after release cannot get far below today's speed. The work has to start earlier |
| No paid Apple Developer membership | Owner's decision. See how people install Cadence, below |
| Update automatically, about once a day, with a switch to turn it off | Owner's decision on 2026-12-30. Apart from the model download it is the only use of the network |
| Updates use GitHub only, and the domain is only the website | Owner's decision on 2026-12-31: shipped copies must keep updating if the domain is lost. Versions 1.0.3 to 1.0.5 still ask the domain, so the site publishes `latest.json` too |
| No releases until 2.0 | Owner's decision on 2026-12-31. Everything ships bundled in 2.0. Until then `updates/latest.json` keeps naming 1.0.5, so a newer build is offered nothing |
| `main` is the only branch that stays, and release tags and pre-releases are dropped as a way of working | Owner's decision on 2026-12-31. Changes still go through a short-lived branch and PR. So the update manifest is a file on `main`, changed by the release PR. Existing branches, tags and releases are not deleted by this decision. One exception: 2.0 ships as a single tagged `v2.0.0` GitHub release, so that 1.0.3 to 1.0.5 can update themselves |
| Trust the signature, not the site | An update is installed only if it is signed with the certificate of the running app, so taking over the site or the downloads is not enough |
| Sign every release with the same free, self-made certificate | Intended to keep Accessibility permission across updates. Must be tested |

### Default and Ultra Fast in 2.0 (owner, 2027-01-01)

Exactly two modes, with no model names anywhere in the interface: **Default** (best accuracy,
large-v3-turbo) and **Ultra Fast** (`base.en`, read in place). One switch, in the menu bar and in
Settings. Default is selected out of the box and the choice is remembered. This replaces the
earlier plan of one default with no switch. A separate Cohere Nano engine is not part of it. The evidence
is in [docs/DEFAULT_MODE_BLUEPRINT.md](docs/DEFAULT_MODE_BLUEPRINT.md).

- Default uses large-v3-turbo and encodes only real sound. Joining finished clauses is
  switched off for 2.0 (owner, 2027-01-02).
- A small model marks words keep or drop. Training it is approved.
- Numbers and symbols may be written as figures. A word may be swapped only for an exact
  sound-alike from the personal dictionary or the words on screen.
- Aims, not yet proven: under 100 ms from release to text, about 100 to 150 MB of private
  memory at peak and 22 MB idle. Model files read in place do not count toward 1.8 GB.
- No 2.0 release until Default meets the private accuracy target.
- Built 2027-01-01: the engine loads large-v3-turbo and encodes only the real sound
  (`engine/patches/0011` and `0012`). Default uses this model.
- **Turbo stays the Default and is made faster** (owner, 2027-01-01). Measured on an M5 MacBook Air before working
  at pauses (commit 55975a2), from release to visible text, middle value and 95th percentile: 161 and 168 ms for
  1.5 s clips, 316 and 501 ms for 5 s, 693 and 1,118 ms for 15 s, 884 and 1,671 ms for 20 s.
- Built 2027-01-01: clauses are transcribed at pauses while the key is held. **Not measured on a real Mac yet.**
  Its accuracy is in the [accuracy lab](bench/accuracy-lab/README.md#joining-clauses-2027-01-01).
  It cannot reach 100 ms for speech without a pause at the end of a sentence: even a 1.5 s clip takes 161 ms, and the last clause is
  often longer. Only a dictation that ends in a pause long enough to finish the work can.
- **No extra warm-up at the key press.** The engine starts at the key press and already runs one full pass on silence
  before it is ready. Keeping the GPU awake until the release is a separate question (draft PR #75).
- Built 2027-01-01: the Ultra Fast switch. **Not tried on a real Mac yet.** Only the chosen mode's
  model is downloaded; either one alone is enough to dictate. While the chosen one is on its way,
  the other one serves. A dictation keeps the mode it started in, and engines still run only
  while they work, so no two models are held for dictation.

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

Hotkey, recording, engine session, drafts, rules, history and insertion, with tests
that force failures. Then compare each speed change with the baseline on the same
Mac and clips, and keep only those that help within the guardrails.

### Step 3: the app around it

Menu bar item, floating waveform pill, setup screens, model download, settings,
dictionary and snippets.

### Step 4: first release

Licence file, packaging, signing, a Homebrew cask, install instructions, and the
memory and network checks.

### Step 5: Polished mode, after v1

Benchmark small local models, choose one that fits, then add the switch.

## How people install Cadence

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

Cadence is offered three ways: a one-line command, a direct download with the
one-time approval explained, and a Homebrew cask.

The one-line command was the owner's request on 2026-12-30. macOS asks for approval
only for apps that a browser or Homebrew marked as downloaded, and `curl` does not
add that mark. So this way of installing has no approval step. In its place,
`site/install.sh` refuses any file that does not match the published checksum or is
not signed with our certificate, and the site says that Apple has not checked the
app. We do not remove the mark from apps that have it.

Once installed, Cadence updates itself, starting with the first release after 1.0.2.
It asks `updates/latest.json` on the `main` branch for the newest version, downloads it from GitHub,
checks it and copies it next to the installed app. Settings then offers **Update Now**,
which installs it at once and restarts. Open windows do not stand in the way, since
Cadence closes its own, but a dictation still in progress is allowed to finish first so
that no word is lost. With **Update automatically** on, it also changes places by itself
when Cadence has no window open and nothing to do and the Mac has been left alone for
five minutes. Copies that cannot be replaced, such as one on the disk image, say so in
Settings.

Current Homebrew code carries the approval over to updates signed by the same
identity. Two test versions signed with our certificate counted as the same app for
macOS. A real update through Homebrew has not been tried yet.

## Risks

| Risk | What we do about it |
|---|---|
| The engine is new and has one author | Fix the version, keep it replaceable, run its tests ourselves |
| A quiet last word is mistaken for silence and dropped | Strict silence check, whole-recording fallback, and tests with quiet endings |
| Speed varies between Macs | Name the Mac in every result and test an M1 before claiming support |
| Some apps reject inserted text | Fall back to pasting, then to history |
| A stolen signing certificate would let someone else publish an update that installs itself | They would also need the GitHub account (or, for versions 1.0.3 to 1.0.5, the domain). Keep the certificate offline and never on a build server |
| macOS may stop an app without an Apple membership from replacing itself (App Management) | The old version keeps working and Settings explains it. Must be tried on a real Mac |
| A lost signing certificate would reset users' permissions | Keep a secure backup outside this repository |

## Cadence 2.0

The owner's aim, stated 2026-12-30: the next major release carries the full feature
list and beats every rival. That is a slogan until each part of it has a number, so
this section says what "beat" means and what would prove it. Nothing here is promised
until it has been measured on a named Mac.

### The scoreboard

| Axis | Best rival today | Cadence today | 2.0 target |
|---|---|---|---|
| Zero Edit Rate | kept private | not measured, and not measurable on our clips | ahead of the best rival, measured by someone other than us |
| Burst latency, p95 | about 80 ms claimed, unverified | 91 ms from a trial on a Mac in use | under 80 ms, method published |
| Peak memory | no rival publishes a figure | 313 MB | 200 MB or less |
| Network | required by every cloud app | none after setup | none |
| Price | subscriptions | free | free |

### What has to be true before we say it

1. A third-party bench, not our arithmetic. We submit to the public app bench and
   report its figure, whatever it says.
2. A clip set with gold punctuation and casing, so Zero Edit Rate is real. Our own
   clips cannot produce it at all; the public split of the bench behind the leaderboard
   can, under the conditions set out below.
3. A published method and a harness anyone can re-run, naming the Mac, macOS version
   and network for every number. This is already a project rule.
4. Rivals measured on the same clips and hardware, on a separate machine. Never on the
   owner's Mac.

### The honest limit

On raw accuracy against cloud models, and on languages, we lose unless we abandon what
makes Cadence worth using: no network, 200 MB, $0, English first. 2.0 beats the field
on Zero Edit Rate by being better at the parts that decide whether a person edits:
casing, punctuation, numbers, names, and doing what was said. If the owner wants the
raw-accuracy crown too, that is a different product with different constraints and
should be argued for openly, not smuggled in.

### What ships in 2.0

Locked by the owner on 2026-12-30. Nothing joins this list unless it directly wins on
speed, Zero Edit Rate or resource use.

**1. Engine, speed and Live Stream Mode**

- The speech model the measurements favour, with the speed and memory changes that hold
  up on the M4 Pro and M5. The 500 ms audio trimming is dropped: on the M4 Pro it made
  the engine slower and less accurate.
- Targets: under 80 ms at the 95th percentile for a short burst, 200 to 250 MB of memory
  at peak, about 22 MB idle.
- Hold the dictation key (Right Option by default): the whole text is inserted at release.
- Double-tap it for Live Stream Mode: a phrase is typed at the cursor after a 0.7 s pause,
  while the person is still speaking. The owner chose 0.7 s on 2026-12-30 over the 1.5 to
  2.5 s phrases first asked for: phrases come out around 8 s long (median), and shorter
  ones made more wrong words and left far more wrong full stops. A second tap or a
  stretch of silence ends it. **Each phrase is finished and formatted before it is typed,
  and typed text is never rewritten** (owner, 2026-12-30), so Cadence never deletes
  anything in another app.
- Finished audio is dropped at once and the GPU rests between phrases, so memory does not
  grow with the length of a session.

**2. Zero-setup Zero Edit Rate, tidying under 2 ms**

- Names on screen, read when the key is pressed.
- The bundled tech and developer words, guarded by context.
- Learning from a manual correction made within 4 seconds. Everyday words are never
  learned.
- The person's own name and their contacts' names, with Contacts access as an optional
  step.
- Styles by app, and spoken lists.

**3. First run**

- One screen for permissions and the model, then straight to a "Try it now" box for a
  first sentence. A quiet link to star the project on GitHub when it is done.

**Also in:** dropping an audio file on the menu bar to transcribe it.

**Not yet measured or settled**

- The 143 MB peak seen on the M4 Pro is `base.en`, Cadence's dictation code and engine
  only. `small.en` peaked at 824 MB without the in-place change, so the 250 MB target is
  unproven for it.
- The short-burst figure is 79 ms median and 85 ms at the 95th percentile (`base.en`,
  1.5 s clips, no text inserted), so the 80 ms target is not met yet.
- How long a silence ends Live Stream Mode. Principle 6 argues for one good default
  and no setting.

### After the benchmarks: four engine and context changes

The owner's list of 2026-12-30. Start once the M4 Pro and M5 runs are done. Each must
show its gain without breaking the targets: under 80 ms burst p95, at most 200 MB peak
memory (tighter than the 250 MB above), about 22 MB idle, and no worse word error rate.

1. **Keep the GPU awake while the key is held.** On trial for 2.0: one job of
   about 0.6 ms every 500 ms, paced by the incoming audio and only to an idle engine. It ends
   with the key and never runs while idle or in Live Stream Mode. With the engine alone it saved
   about 9 ms with `base.en` on the M5
   ([results](bench/results/m5-overnight-2026-12-31.md)). Its effect on the battery is unmeasured.
2. **Choose the next token on the GPU** instead of copying the scores back each step.
   Profile first: the 16% overhead figure has not been measured. PR #24 touches the same
   loop.
3. **8-bit or 5-bit weights** for the model the comparison favours. The engine cannot
   load them today, so this needs new GPU kernels. The converter in PR #42 turns them into
   16-bit weights, which keeps their errors but saves no memory.
4. **Use the text before the cursor to fit the insertion** (capital or not, spacing, list
   position). Cadence already reads up to 1,000 characters around the cursor for names,
   off the path to insertion and never in password fields; what is new is using the last
   200 for shape. It must never delay the text.
   Built 2026-12-30, not yet tried on a person's Mac. `CursorFit.swift` holds the rule: a
   missing space, a lowercase everyday word when a sentence is carried on, and no second
   bullet or number. The text comes from the read made at the key press, and is used only
   if the field and cursor are still as they were, so no new question is put to the app.
   Code, terminals, snippets and dictionary spellings are left alone. History keeps the
   unfitted text. In Live Stream Mode only the first phrase is fitted; later ones are
   joined to what was typed. Known limit: a heading followed by a space, on the same
   line, looks like an unfinished sentence.

### Zero setup: how 2.0 gets names right

The owner's direction, stated 2026-12-30: nobody should have to open Settings or fill in
a Personal Dictionary to get names, brands and formatting right. Whatever 2.0 does has
to work on a fresh install with nothing configured. Four parts, each naming the cost it
must stay inside:

1. **Words already on the screen.** At the moment the key is pressed, read the focused
   window's title, the file path and nearby visible text through Accessibility, so a
   word the person can see ("Whop", a repository name, a colleague's name) wins a
   phonetic tie-break. Under 2 ms, entirely local, nothing stored beyond the dictation.
2. **A built-in modern lexicon.** A pre-compiled phonetic table of developer, AI and
   internet proper nouns, guarded by surrounding context so ordinary English is never
   replaced by something that sounds like it. Under 1 ms.
3. **Learning from corrections, silently.** When a person edits a word we inserted,
   within a few seconds, learn that mapping locally without asking. This replaces the
   dictionary as a thing a person has to fill in.
4. **Sentence shape and spoken commands.** Full stops, capitals and paragraph breaks
   that match what people send, plus "new line", "bullet point" and "scratch that".

Built 2026-12-30, not yet tried on a person's Mac: all four parts. `TextPipeline.swift`
sets their order. Whenever a rule is unsure, the words stay as they were said.

- **Screen:** a name on the screen only confirms a name in the built-in list. It does not
  add new ones, so a colleague's name is not fixed this way yet.
- **Corrections:** learned only if the new word is not an everyday word and resembles
  what was heard, in spelling or, for names no dictionary knows, in sound. If the word that was heard is a real name, such as "Paris", it takes
  two corrections.
- **Line breaks:** the engine starts a line for every segment, which says nothing about
  what the person meant. Only a spoken "new line" or "new paragraph" makes a break.
- **Measured** on the public dictation split. Results on this dataset are kept private.

The precedent matters: the personal dictionary fed to the model as an initial prompt
made accuracy worse by 1.62 points and cost 580 ms, because the model does not take
hints that way. Everything above therefore works on the text the model produced, not on
the model. It also cannot repair a word heard as a different word; only the four parts
that decide whether a person edits are ours to win.

### Writing for the app in front

The owner's specification, given 2026-12-30. Tidying a transcript must stay under 2 ms in
total, cost nothing while idle and use no network. Faithful beats polished here as
everywhere: when a rule is unsure, the words stay as they were said. Each part is a pull
request of its own, so that any of them can be taken out again.

1. **Styles by app.** Chosen at the key press from the app in front, or from the tab title
   in a browser, in under 0.2 ms.
   - *Code and Terminal:* keep the case and the symbols of code, and write commands as
     commands. In a terminal nothing we write may contain a line break, because a line
     break runs the command.
   - *Email:* the greeting and the sign-off go on lines of their own, with full
     punctuation.
   - *Chat:* like everywhere else, unless the person chooses the casual style: no full
     stop after one short sentence and, as a further choice, a lowercase start.
   - A simple choice per app in Settings.
2. **Spoken structure**, in under 0.5 ms. "Number one … number two …" and "First, …
   Second, … Third, …" become a list, only when it is clearly a list. "New line" and "new
   paragraph" need a pause on both sides.
3. **"Start over" and "scratch that"** clear what was dictated so far. Off unless chosen.
   What is cleared, text and audio, stays in History.
4. **Learning from corrections** watches for 4 seconds after the text is inserted.

The choice of a style per app, the casual chat style and the "start over" switch are
settings. The owner approved them as exceptions to principle 6, "One good default beats a
setting", on 2026-12-30. See `PRINCIPLES.md`.

**Why "start over" works at release and not while the key is held.** The only text we have
during a recording is the draft made at a pause of 0.3 seconds, and a draft cannot tell a
command from the beginning of a sentence. "Start over. [pause] with the new design" looks
exactly like the command until the rest is heard, and by then the words would be gone.
Drafts also do not exist without a pause, in the first moments while the engine loads, or
after 60 seconds. The finished transcript has none of these problems, so the decision is
made there. The result is the same text; what is missing is a sign on screen at the moment
of speaking.

### The Zero Edit Rate ruler changed on 2026-12-30

Voice Arena publishes the public test split of the dataset behind its leaderboard: 151
clips, 71 speakers, 43.9 minutes, seven domains, with two references per clip, one of
what was said and one of what should land on the page. That removes requirement 2 above
for comparison purposes: we can be measured on the same clips the leaders were.

Two conditions come with it, and both are recorded here because getting them wrong would
produce a number that flatters us.

- **Their licence is CC-BY-NC-4.0.** The audio and references are never committed to
  this repository, never redistributed, and never shipped. Our own CC-BY clip set stays
  a separate job, needed only if we want a set we can publish.
- **Their headline is not string equality.** Zero Edit Rate there is a 3-of-5 majority of
  five language-model judges asking whether a draft could be sent as-is. Our harness
  measures exact equality, which is stricter. The two numbers are never compared. We
  report exact equality as a floor and only claim a comparison once the judged protocol
  is run on the same clips.

### Not in 2.0

Cloud models, telemetry, Electron or a web wrapper, Intel Macs, an account system,
rewriting selected text by voice, other languages and platforms, and
any claim that needs our own ruler to look good.

### Order

The sequence is gated, not scheduled:

1. Baseline and Zero Edit Rate floor on the owner's M5.
2. Land the measured speed and memory wins as they pass.
3. Build the gold clip set, then make Zero Edit Rate real.
4. Do the formatting and command work, measuring against the leaders.
5. Submit to the public bench and publish our scorecard.
6. Polished mode.
7. Languages and other platforms, only after the rest is proven.

### The model question, reopened on data

The accuracy work merged on 2026-12-30 closed every decoder-side idea: a personal
dictionary used as an initial prompt, wider beams, and retries on unsure windows all
made the held-out set worse or changed nothing. The reason is in the data: 330 of 358
errors are confident mishearings of ordinary words, and a repetition loop scores a
higher confidence than the correct sentence. Formatting cannot repair a word that was
heard wrongly, so Zero Edit Rate is capped by the model until the model changes.

The decision is reopened on measurements rather than opinion, and only once the speed
and memory wins have landed (trimmed encoder, queued decoder, one model buffer):

1. Build the engine with `small.en` and measure it with `bench/perf.sh full` on the
   owner's M5: burst median and p95, peak memory, and held-out word error rate.
2. Repeat with quantised weights, if `whisper.blood` can load them, and record whether
   accuracy survives.
3. Choose 2.0's default from those tables against the stated limits, 80 ms bursts and
   200 MB peak.

Until then `base.en` stays the default. Every measurement here needs the owner's Mac
and a green pull request, as CLAUDE.md requires.

### What the owner decided (2026-12-30)

- **Languages:** English only for 2.0. Multilingual waits until after it ships, to
  protect the latency and memory targets.
- **Platforms:** macOS on Apple silicon only. Windows and iOS are out of scope for 2.0.
- **Rival numbers:** build the harness first. Run it later on bare metal, a rented M4
  mini or the owner's M5 overnight, and disclose the region and network with every
  number. Vendor marketing figures are not accepted as evidence.
- **Accuracy:** win Zero Edit Rate with formatting, numbers and casing, self-corrections,
  the personal dictionary and voice commands, while staying under 200 MB peak. No
  bigger model.

### Decisions on the first dictation score (2026-12-30)

`base.en` was scored on the public dictation split, on a Linux stand-in for the engine
([PR #36](https://github.com/koryei/Cadence/pull/36)). Misheard words were most of the
failures. Results on this dataset are kept private.

- **Model:** no decision yet. The owner wants to see a comparison of models first.
  Until then "No bigger model" above is under review, and `base.en` stays the default.
- **Contacts:** Cadence asks for Contacts access during setup, to learn people's names.
  It is optional. Built 2026-12-30, together with the name of the Mac account, which needs
  no permission. Both are only held in memory. A misheard word becomes one of these names
  only if it is no English word and no real name in `packaging/known-words.txt`, so "Corey"
  is never changed into "Koryei".
- **Releases:** work from this push is merged to `main` only. No new release until the
  owner has reviewed it.

### Model direction and overnight work (owner, 2026-12-30)

- **Parakeet is dropped for 2.0.** It returned no text for one 23.6-second clip in two
  of three runtimes, which breaks "never lose words", and it needs a second engine.
- **`small.en` is the candidate for the 2.0 default.** `base.en` stays the default until
  `small.en` is measured on a Mac with the memory and decoder changes stacked. The
  standard mode still has to meet 500 ms; Live Stream Mode's phrase-by-phrase typing
  does not help someone who holds the key.
- **Order:** fix the Mac checks on #21 and #43, merge #21, rebuild #24 on it, then #43,
  then #50 (its engine patch must be renumbered and rebuilt on the others).
- **Overnight merges:** #21, #43, #24, #50 and #71 may merge once green and after a
  second-opinion review, with at most two fix attempts per branch. Anything else,
  including #63, waits for the owner.

### Next after the overnight benchmarks (owner, 2026-12-30, after trying Live Stream Mode)

The owner tried Live Stream Mode on the M5 and found it works well. Queued, not started:

1. **Hear whispers, ignore the background.** Try Apple's voice processing
   (`setVoiceProcessingEnabled`) and judge speech by the engine's speech probability as
   well as loudness. Goal: distant voices, TV and room hum are not typed, and quiet
   close-microphone whispering is. Measure whispered words lost before and after: a
   filter that drops them breaks principle 1. Apps cannot switch on macOS Voice
   Isolation themselves; the user picks the microphone mode.
2. **Show phrases sooner in Live Stream Mode** without more full stops in mid-sentence.
   A shorter pause alone will not do it.
   It needs a better sign that a phrase has ended.

### North star for 2.0 (owner, 2026-12-30)

First on all three axes on Apple silicon. These are targets, none is met yet.

| Axis | Target |
|---|---|
| Speed | burst latency under 80 ms |
| Accuracy | Zero Edit Rate ahead of Wispr Flow, Superwhisper and FluidVoice |
| Efficiency | idle under 50 MB (about 22 MB today), 0% idle CPU and GPU, no telemetry, peak within 1.8 GB |

The stronger model may use memory up to the existing 1.8 GB guardrail in
[GOALS.md](GOALS.md). This replaces "No bigger model" and the 200 MB peak above.
Which model ships is still decided from the measurements.

### Feasibility and plan for the three goals (2026-12-30)

Results on this dataset are kept private. The verdicts:

| Goal | Verdict |
|---|---|
| Efficiency | Reachable. About 22 MB idle and no telemetry today. Peak with a stronger model still needs a Mac figure |
| Speed, bursts under 80 ms | Plausible with `base.en` and a trimmed encoder. Doubtful with `small.en`. Unmeasured |
| Accuracy, ahead of the published leader | Not reachable with the models tried then. That figure is scored by AI judges, so it is also not the same ruler |

**Accuracy goal, approved by the owner on 2026-12-30:** beat Wispr Flow,
Superwhisper and FluidVoice on the same clips, the same Mac and the same scoring.
This replaces the earlier leaderboard figure. A second engine for a non-Whisper model is not yet
approved: show the owner the numbers and ask first.

Order of work. Each step ends in numbers that decide the next:

1. Measure the speed and memory changes on the M5 (#21, #24, #25) and merge what holds up.
2. Connect name matching and formatting (#41, #44, #45) and measure again.
3. Compare more models (Parakeet, Distil-Whisper, large-v3-turbo), then time the best on a Mac.
4. If a non-Whisper model wins, run it in a new engine behind the same interface.
5. Measure the rivals on the same clips.
6. Real microphone and real app testing by the owner, then 2.0.
