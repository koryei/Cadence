# Cutting speech into phrases, 2026-12-30

Live Stream Mode transcribes one phrase at a time and never changes what it typed. So
two questions decide how long a pause has to be before a phrase ends: how many words come
out wrong, and how often a full stop lands in the middle of a sentence.

**What ran:** `bench/accuracy-lab/phrases.py` on a Linux server, with `base.en` in the
accuracy lab's CPU port of the engine. **It is not the shipped engine and not a Mac**, and
it says nothing about speed. The clips are from Voice Arena. "Wrong words" counts against
what was said, fillers included, before any tidying.

## Choosing the pause: every third clip, 51 clips, 2,177 words

| A phrase ends after | Wrong words | Phrases | Median length | Cuts in mid-sentence that left a full stop |
|---|---:|---:|---:|---:|
| (whole clip at once) | 227 (10.4%) | | | |
| 0.3 s of quiet | 225 (10.3%) | 230 | 2.7 s | 64 of 107 cuts |
| 0.3 s, phrase at least 1.5 s | 256 (11.8%) | 197 | 3.3 s | 59 of 100 |
| 0.5 s, phrase at least 1.5 s | 217 (10.0%) | 120 | 5.1 s | 21 of 40 |
| **0.7 s, phrase at least 1.5 s** | **200 (9.2%)** | 83 | 7.8 s | **5 of 16** |

- **Whenever a cut falls inside a sentence, the model almost always ends it with a full
  stop.** The only cure without rewriting is to cut there less often.
- **The price is delay.** Phrases have a median of 7.8 seconds, not the 1.5 to 2.5 that
  the plan for 2.0 asks for. No pause that was tried gives phrases that short, and the
  ones that come closest leave a wrong full stop at more than half of the cuts.
- The differences in wrong words are small for a set of this size. The full stops are not.
- Cuts are counted where the word before them could be matched with the reference.

The owner chose 0.7 s on 2026-12-30 with this table in view.

## As the app cuts now

A second review led to a simpler rule: 0.7 s of quiet ends a phrase, whatever its length,
once it holds at least 0.3 s of sound loud enough for speech. A click or breath stays with
the words that follow.

| | Wrong words, whole clips | Wrong words, phrases |
|---|---:|---:|
| All 151 clips, 6,924 words | 698 (10.1%) | 675 (9.7%) |
| The 100 clips not used to choose the pause, 4,747 words | 471 (9.9%) | 475 (10.0%) |

- **Cutting costs no accuracy in words worth mentioning.** It does cost sentences: in the
  100 clips, 10 of 37 cuts left a full stop in the middle of one.
- Phrases have a median of 8.5 seconds.

## Sounds that are not speech

Transcribed alone, a click makes the model invent text, such as "Okay." thirty times. When
every pause of 0.3 seconds was a cut, that made 1,120 wrong words instead of 225. Now a
click can only stand alone at the very end. Six did in the 151 clips: five gave only dots
and one gave "You". None had been said, and the app types none of them. If such a text
could have been spoken in the time, as with "You", the app keeps the recording.

If the engine has no words for a sound long enough to be speech, the app stops typing and
keeps the recording. That happened in none of the 244 phrases.
