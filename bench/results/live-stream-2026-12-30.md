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

## The noise rule

A phrase with hardly any loud sound makes the model invent text, such as "Okay." thirty
times. Without the rule, wrong words at 0.3 seconds were 1,120 instead of 225. The app does
not type a transcript if less than 0.3 s was loud **and** the model itself doubts that
anyone spoke, or it has more words than fit into the time.

Over all 151 clips it dropped 13 transcripts: "Okay" loops, single dots, one "You" and one
invented sentence. None of them had been said. If the dropped text could have been spoken
in the time, as with "You", the app keeps the recording, so that a very quiet word can
still be recovered from History.

## Checking the choice: the 100 clips not used above, 4,747 words

| | Wrong words |
|---|---:|
| Whole clip at once | 471 (9.9%) |
| Phrases, as the app cuts them | 471 (9.9%) |

**Cutting at 0.7 seconds costs no accuracy in words here.** It does cost sentences: 14 of
the 44 cuts left a full stop in the middle of one, about one in every seven clips.

"As the app cuts them" also accepts a pause of 0.3 s once a phrase is 25 s long.
