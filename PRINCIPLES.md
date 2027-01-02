# Design principles

These rules settle tradeoffs when no plan covers the case. They are in priority
order: when two conflict, the earlier one wins. Read this file before proposing
options on any tradeoff.

The project owner approves every change to this file.

## 1. Never lose words

**Rule:** When keeping someone's speech conflicts with speed or tidiness, we
keep the speech.
**Because:** repeating a lost thought is worse than waiting or tidying up.
**Example:** we reject deleting a recording before its transcript is saved.

## 2. Local beats capable

**Rule:** When a better result would need a cloud service, we take the local
result.
**Because:** privacy and offline use are the reasons to choose Cadence.
**Example:** we reject an optional cloud model, even a more accurate one.

## 3. Faithful beats polished

**Rule:** When nicer writing conflicts with what the person said, we keep what
they said. Cleanup may remove, punctuate and format. It never adds meaning.
**Because:** people must be able to trust the text without rereading it.
**Example:** we reject rewriting a blunt message to sound friendlier.

## 4. Fast beats polished

**Rule:** When cleanup would miss the time limit, we insert the plainer text.
**Because:** dictation is only worth using if it keeps up with the person.
**Example:** we reject a better cleanup model that takes a second in the
standard mode.

Polished mode is an approved exception with its own, longer limit. The rule
still applies inside it: if the AI runs past that limit, the plainer text goes in.

## 5. Light beats instantly ready

**Rule:** When faster starts would need more idle memory or background work, we
stay light.
**Because:** a menu bar app should cost nothing while it waits.
**Example:** we reject keeping speech or cleanup models in memory while idle.

## 6. One good default beats a setting

**Rule:** When we could either choose well or ask the user to choose, we choose.
**Because:** Cadence should work without configuration or technical knowledge.
**Example:** we reject a model picker during onboarding, and any setup step
inside the app that needs a terminal.

The two dictation modes, Default and Ultra Fast, are an approved exception, because no
single model is both the most accurate and the quickest, and only the person knows which
matters more to them. Default is chosen out of the box, and neither mode names a model.

The Polished mode switch is an approved exception, because it trades speed for
quality in a way only the user can judge.

The "Update automatically" switch is a second approved exception. It is on by
default. People who chose Cadence for its privacy can use it to stop every network
call after setup.

The writing switches are a third group of approved exceptions: the choice of a style
per app, the casual chat style with its lowercase start, and clearing text by voice
("start over"). Each changes what someone's words look like, or removes them, which
only that person can decide. The defaults need no setup, and clearing by voice is off.

## 7. A finished core beats wide coverage

**Rule:** When covering more cases conflicts with finishing the main dictation
loop, we finish the loop.
**Because:** one thing that works every time is more useful than many that
mostly work.
**Example:** we reject other languages, Intel Macs and fixes for rare apps until
the main loop is solid.

## Changelog

- 2026-12-29: Initial set, approved by the project owner.
- 2026-12-29: Recorded Polished mode as an exception to principles 4 and 6. The
  owner approved it because full AI cleanup is unlikely to fit within 500 ms.
- 2026-12-30: Recorded the "Update automatically" switch as a second exception to
  principle 6. The owner approved it so that people can switch off all network use
  after setup.
- 2026-12-30: Recorded the writing switches as exceptions to principle 6, approved by
  the owner.
- 2027-01-02: Recorded the Default and Ultra Fast modes as an exception to principle 6,
  approved by the owner.
