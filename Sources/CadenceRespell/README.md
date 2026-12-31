# CadenceRespell

Fixes the spelling of names and brands in a finished transcript, so that nobody
has to open Settings or fill in a personal dictionary to get "Claude Code" or
"Tailscale" right.

This module is **not wired into the app**. It is a library, a seam and a set of
tests, waiting for review. See [Where it goes](#where-it-goes).

## Why after the model, not inside it

The speech model mishears confident, ordinary words: 330 of the 358 errors on
the 504-clip held-out set are mishearings, not punctuation. Feeding it a list of
names makes it worse. A personal dictionary used as an initial prompt cost 1.62
points of word error rate and 580 ms, so the answer is not to tell the model
what to listen for.

It is to catch the mistake afterwards, on the text, where it costs almost
nothing and where a wrong guess can be caught before it lands.

## The three parts

### 1. A bundled name list

[`Resources/proper-nouns.txt`](Resources/proper-nouns.txt) holds **90 entries**:
41 whose sound cannot be mistaken for English, and 49 that are also ordinary
English words and so need the sentence to point at them. With the accepted
mishearings that is 112 spellings, all read into one index when the app starts.

Three tab-separated columns: the spelling we want, other forms the model writes
instead, and the words that show the name is meant. Lines starting with `#` are
notes. Adding a name is one line; nothing in Swift changes.

```
Kubernetes	cooper netties,cooper nettys,kubernetties
Tailscale	tale scale,tail scale
Cursor		agent,autocomplete,completion,...
```

**Where the names came from.** The list was written for this change, from the
tools, products, people and places a general English speech model mishears or
lowercases. Nothing was copied from a dataset, so there is no third-party
licence to carry and no attribution to give. It is a judgement, and it should be
reviewed as one: the 49 that need context are the arguable half, and each is one
line to remove.

**Deliberately absent.** "Claude" on its own, because it sounds exactly like
"cloud" and no sentence makes that guess safe; "Claude" appears only inside
"Claude Code". Also "git", "go", "bun", "edge" and "arc": everyday words whose
sound is a two-letter key, which cannot be trusted to mean one thing.

### 2. A phonetic key

[`DoubleMetaphone.swift`](DoubleMetaphone.swift) is Double Metaphone, the scheme
Lawrence Philips published in 2000, in pure Swift with no dependency. It turns a
word into the sounds it is made of, which is what lets "clawed" and "Claude"
agree, and "tale" and "tail" agree.

Keys are precomputed for every spelling in the list when the lexicon is built,
so a lookup during a dictation is a hash lookup, never a walk through the list.

Five deliberate departures from the published rules, all in the file's opening
comment:

- **Keys run to eight sounds, not four.** Philips cut them to four because he
  was matching surnames. Four is too short here: at four, "enters the" and
  "anthropic" are both `ANTR`. Whole keys keep them apart.
- **Each word is keyed on its own**, so the rules that need a space in a name
  ("van ", "von ", "san ") never fire. They only choose between a `k` and an `x`
  sound, and no name in the list needs them.
- **A secondary key may run out of sounds** without stopping the primary one, so
  a short second pronunciation cannot truncate the first.
- **Where the published rules step over a letter they never accounted for**, one
  letter is stepped over instead, so no sound is silently lost.
- **A doubled consonant is said once**, so `settle` is `STL` and not `STTL`.

**Known collisions**, each asserted in
[`DoubleMetaphoneTests`](../../Tests/CadenceRespellTests/DoubleMetaphoneTests.swift)
and each guarded by a rule below:

| Two things that sound the same | Key |
|---|---|
| settle, Seattle | `STL` |
| reads, red is, Redis | `RTS` |
| up, app, Whop | `AP` |
| cloud, clawed, Claude | `KLT` |
| opened, Ubuntu | `APNT` |

### 3. The context guard

[`ContextGuard.swift`](ContextGuard.swift) decides whether a name found by sound
may be written. **Every rule can only say no**, so a mistake leaves the text
alone rather than putting a wrong word in someone's message. Each rule has its
own reason, and its test asserts the reason, not just that nothing changed:

| Rule | Why | Test |
|---|---|---|
| Fewest letters | A name is never written over one or two letters | `A single letter never starts a name` |
| No capitals | "TAIL SCALE IS DOWN" is a heading or an old book, not speech | `Words in capitals are left alone` |
| Not only function words | "in the" and the name "Anthea" are both `AN0` | `A span of nothing but function words is never a name` |
| Same length, give or take one letter | Two letters of difference is a different word | `A name is only written over words of about the same length` |
| Enough sound | A key of three sounds or fewer covers half of English | `A match on three sounds or fewer needs the same letters` |
| Letters are close | Sounding alike finds a candidate; the letters decide | `Words that merely share consonants are not a name` |
| Plain space only | A comma or a full stop is a real break | `Two words are only joined across a plain space or a hyphen` |
| Already right | Text that already says the name is left exactly as it is | `Text that already says the name is left exactly as it is` |
| Context, when the name sounds like English | "swift", "react" and "cursor" are words | `A name that is also an ordinary word is not written without context` |
| Not used as a thing or an action | "move the cursor in the editor", "react when" | `A context word does not make a verb into a name` |
| Nothing follows but a verb's object | "in the meeting, zoom the video" | `A name that is also an ordinary word is not written without context` |

**Case is never evidence, in either direction.** The first word of a sentence is
always capitalised, so a capital there says nothing; a capital in the middle says
nothing either, because the speech model already capitalises every name it
recognises, and if it had heard the name the text would already be right. So
`Mark the boxes` stays a verb, and there is no rule that would make it a name.
That decision has its own test: `A capital is not evidence, sentence-initial or
otherwise`.

The other half of the same idea: **context words inside the name do not count as
context for the name**. "code" is one of the words that shows "Claude Code" is
meant, but in "the cat clawed code into the plaster" it is part of the thing
being matched, so it proves nothing.

## Measured cost

On the Linux build container that CI uses (`swift:6.4.4`, x86-64, `-c release`),
a 30-word sentence costs **0.45 ms**. The command and its output, run three
times:

```console
$ for i in 1 2 3; do docker exec respell-dev swift test -c release --filter Speed; done
RESPELL named 0.000449169 seconds plain 0.000442915 seconds lexicon-load 0.002870778 seconds
RESPELL named 0.000450971 seconds plain 0.000441802 seconds lexicon-load 0.002899579 seconds
RESPELL named 0.000447017 seconds plain 0.000441129 seconds lexicon-load 0.002901408 seconds
RESPELL sixty 0.000920736 seconds
```

- **named**: 30 words containing a name to fix, fastest of 200 runs: 0.45 ms.
- **plain**: 30 words with no name in them, which is the expensive case because
  every word pair is looked up and none is found: 0.44 ms.
- **sixty**: the same sentence twice, 0.92 ms, so the cost is linear in words.
- **lexicon-load**: 2.9 ms, once, when the app starts. It is not in the budget
  for a dictation, which is what "amortised at startup" means.
- The slowest run seen in review was 0.54 ms; a busy machine moves the figure,
  and the test asserts only the 1 ms budget.

The first version of this cost 2.46 ms, because it built a string for each word
pair and hashed it. Holding the words as bytes and the keys as packed numbers
took it under the budget with no change in behaviour; all the other tests pass
before and after.

A Mac will be faster than this container, but that is not measured, and no
number here is claimed for a Mac.

## What it will not fix

- **A word the model heard as something else entirely.** "Cooper netties" only
  becomes Kubernetes because the list says so. A mishearing nobody wrote down,
  more than two letters from the name, is left alone: `figma` and `phycma` are
  found by sound, but that stop of precision is what keeps "opened" from
  becoming Ubuntu.
- **A name that is not in the list.** 90 entries is a start, not an answer. The
  list is one line per name to extend.
- **A name the list knows but the sentence does not support.** The 49 entries
  that need context will not be written without it. A person who says only
  "clawed code" gets "clawed code" back.
- **Anything but the spelling.** It never adds, removes or reorders a name, and
  it cannot repair punctuation, numbers or a self-correction. It changes how a
  name is written, and nothing else.
- **Text that is not English**, because the list and the rules are English.

## Where it goes

`TextPipeline` in `CadenceMac` calls it, after the personal dictionary and before
snippets. A spelling the person chose is passed in as `keeping` and is never changed,
and a snippet's text is never touched.

The name list is compiled into the program, so there is no file that a packaged app
could be missing.

## Reading the screen

`NameMatcher` in `CadenceMac` fills in `Respeller.Context` with the names that
`ScreenReader` found at the key press. The names of installed apps are left out: having
Slack does not make every "slack" a name.

**What it does with them.** A harvested term that matches a name in the list, or
one of its accepted spellings, is evidence that the name is meant, exactly as a
context word in the sentence is. Nothing else changes: the phonetic match, the
length, the letters and the rest of the guard still have to allow it, so a
harvested word can only help a name that already sounded right.

**What is deliberately not here.** A name that is on the screen but not in the list is
not learned from it. With "ScreenReader" in a window title, "screen reader" would become
"ScreenReader" in every sentence.

## The person's own names

`PersonalNames` writes the names of the person and of their contacts. It does not use the
phonetic key: "Koryei" and "corié" both come down to "KR", and so does "core". It compares
spellings after evening out letters that sound alike, and only for a word that is not in
`packaging/known-words.txt`, a list of 290,000 English words and real names.

- **The person's own name** may differ in up to a third of its letters ("coriene").
- **A contact's name** may differ in one letter, from five letters up ("Okafar").
- **What still gets through:** a mishearing that is itself a word or a real name ("Corey A",
  "Korea"), one with another first sound, and one that differs more. A real name that the
  list lacks can be changed into a similar one from Contacts.

On the 151 Voice Arena transcripts with 336 names as contacts it fixed three ("Okafar",
"Okahor", "Mureno") and damaged one: "Prisma" became "Prisha".

## Tests

```console
$ swift test                # everything, on Linux or a Mac
$ swift test -c release     # adds the two speed tests
```

- `DoubleMetaphoneTests`: one key per sound, the second pronunciation, silent
  letters, unrelated words kept apart, and the known collisions written down.
- `LexiconTests`: the shipped file is read whole, the file's format, the errors
  for a broken line, every key precomputed, and the four ordinary words in the
  request marked as needing context.
- `RespellerTests`: what it fixes, the marks and possessives it keeps, every
  guard with the rule that stopped it, idempotence, and 49 sentences of ordinary
  English that must not change.
- `SpeedTests`: the 30-word budget above, and 60 words for the slope.

36 tests in all, one of them 49 sentences of ordinary English.

## On ordinary English

The list was run over the 504 reference transcripts the benchmark already holds,
9,896 words of ordinary held-out prose, in their original capitals and again in
lower case: **no transcript changed**. That corpus is 19th-century book text, so
it is a hard test of the guards and not a sample of modern dictation. The 49
sentences in `RespellerTests` are the modern half.

Three false positives found on that corpus are why three rules exist: "waste in"
became Austin, "settle" became Seattle, and "opened" became Ubuntu. Places now
need context, and the letter-distance rule came out of the third.

On 2026-12-30 every word of a list of 370,000 English words was also tried on its own.
That found "engines" becoming Nginx and "nests" becoming Next.js, which now need context.
"Will", "Mark" and "Grace" were removed, because "the meeting will start" became "the
meeting Will start". What is left are names, their own lowercase forms and obscure words
such as "versal".
