"""Turns clean dictations into rambling ones, and knows which words were added.

It adds what people do when they speak without a script: "um", a word said twice, a sentence
started again, a value taken back. Everything it adds is marked "leave out", so the answer is
always known. It also adds words that must stay although they look like stumbles, such as
"I mean" or "sorry" with nothing taken back, because the marker has to learn that difference.
"""
import pathlib
import re

import frames
import guard

PARAGRAPHS = pathlib.Path(__file__).with_name("paragraphs.txt")
HESITATE = "um uh um uh er uhm".split()
FILL = ["like", "you know", "like", "you know", "sort of"]
OPEN = ["so um", "okay so", "um so", "uh", "um", "yeah so", "so", "well um", "alright so", "okay so um"]
CUES = ("no wait|no wait|wait no|sorry|sorry|I mean|I mean|actually|actually no|no actually|no sorry|or rather|"
        "make that|scratch that|hang on|oh wait|wait|sorry I mean|no I mean|I meant|my mistake|correction|"
        "actually make that|no no wait|hold on|well actually|let me rephrase that|oh sorry").split("|")
HARMLESS = ["I mean", "actually", "I mean", "sorry", "well actually"]  # said without taking anything back
GROUPS = [
    "Monday Tuesday Wednesday Thursday Friday Saturday Sunday tomorrow today tonight".split(),
    "January February March April June July August September October November December".split(),
    "two three four five six seven eight nine ten eleven twelve fifteen twenty thirty forty fifty".split(),
    "first second third fourth fifth sixth last next".split(),
    "morning afternoon evening night".split(),
    "he she they we".split(), "his her their our my your".split(), "this that".split(), "is was".split(),
    "left right".split(), "big small long short new old good bad great nice easy hard".split(),
    "red blue green yellow black white grey brown orange".split(),
    "send write make take get buy bring call ask show tell give put check".split(),
]
ALTERNATIVES = {word.lower(): group for group in GROUPS for word in group}
PHRASE_STARTS = {"the", "a", "an", "my", "your", "our", "in", "on", "at", "to", "for", "with", "from", "about", "of"}


def paragraphs(part):
    train, valid = PARAGRAPHS.read_text().split("== valid\n")
    return [line for line in (train if part == "train" else valid).splitlines() if line and not line.startswith("#")]


def fill(text, r):
    return re.sub(r"\{(\w+)\}", lambda m: r.choice(frames.SLOTS[m.group(1)]), text)


def sentences(text):
    return [s.split() for s in re.split(r"(?<=[.?!])\s+", " ".join(text.split())) if s]


def nouns(texts):
    """Words that follow "the" somewhere, to build a believable wrong first try."""
    found = {m.lower() for text in texts for m in re.findall(r"\bthe ([a-z]{3,})(?= (?:and|is|was|in|on|of|to)\b|[.,?!])", text)}
    return sorted(w for w in found if w not in PHRASE_STARTS and not guard.is_protected(w))


def bare(word):
    return word.strip(".,?!;:\"")


def said(words, drop, mark=""):
    """Words as (word, leave out) pairs, with a pause mark after the last."""
    words = [bare(w) or w for w in words]
    if words:
        words[-1] += mark
    return [(w, drop) for w in words]


def pause(r):
    """How a speech engine writes a break in the middle of a sentence."""
    return r.choices([",", "", "...", "-", "\u2014", "."], [55, 20, 8, 5, 4, 8])[0]


def cue(r):
    words = r.choice(CUES).split()
    if len(words) > 1 and r.random() < 0.25:
        words[0] += ","  # "no, wait"
    if r.random() < 0.12:
        words.insert(r.randrange(len(words) + 1), r.choice(HESITATE) + ",")
    return [(w, True) for w in words[:-1]] + [(words[-1] + pause(r), True)]


def hesitation(r):
    return said([r.choice(HESITATE)], True, r.choice([",", ",", ""]))


def take_back(tokens, i, pool, r):
    """A wrong first try for the words from place i, or None. Returns only what was added."""
    word = bare(tokens[i])
    group = ALTERNATIVES.get(word.lower())
    lead = []
    if group:
        wrong = [r.choice([w for w in group if w.lower() != word.lower()])]
        # People often start again a little earlier: "on Monday, sorry, on Tuesday".
        back = r.choice([0, 0, 1, 2])
        lead = tokens[max(0, i - back):i] if back else []
    elif re.fullmatch(r"\$?\d[\d,.]*%?", word):
        wrong = [re.sub(r"\d", lambda m: r.choice("123456789"), word, count=1)]
        if wrong[0] == word:
            return None
    elif word.lower() in PHRASE_STARTS and i + 1 < len(tokens) and pool:
        wrong = [word] + (["the"] if word.lower() in {"in", "on", "at", "to", "for", "with", "from", "about", "of"} else [])
        wrong += r.choice([[], [], [r.choice(ALTERNATIVES["big"])]]) + [r.choice(pool)]
    elif r.random() < 0.3 and len(word) > 3 and pool and word[0].islower():
        wrong = [r.choice(pool)]
    else:
        return None
    if any(guard.is_protected(w) or guard.plain(w) == "no" for w in lead + wrong):
        return None
    return len(lead), said(lead + wrong, True, pause(r)) + cue(r)


def start_again(tokens, others, r):
    """An abandoned opening, then the real sentence."""
    how = r.random()
    size = min(len(tokens) - 1, r.choice([1, 1, 2, 2, 3, 3, 4, 5]))
    if size < 1:
        return []
    if how < 0.55:  # the same opening
        opening, mark = tokens[:size], pause(r)
    elif how < 0.75:  # the same opening with another end
        opening, mark = tokens[:size] + r.choice(others)[size:size + r.choice([1, 2])], pause(r)
    else:  # another thought altogether
        opening, mark = r.choice(others)[:r.choice([2, 3, 4, 5, 6])], pause(r)
    if any(guard.is_protected(w) or guard.plain(w) == "no" for w in opening):
        return []
    added = said(opening, True, mark)
    if how >= 0.55 and r.random() < 0.75 or r.random() < 0.08:
        added += cue(r)
    elif r.random() < 0.35:
        added += hesitation(r)
    return added


def ramble(text, others, pool, r, heavy=1.0):
    """One clean dictation, spoken badly. Returns its words and which of them to leave out."""
    out = []
    for tokens in sentences(text):
        if r.random() < 0.16 * heavy:
            out += said(r.choice(OPEN).split(), True, r.choice([",", ""]))
        if r.random() < 0.20 * heavy:
            out += start_again(tokens, others, r)
        elif r.random() < 0.05 * heavy:
            out += said(r.choice(HARMLESS).split(), False, ",")
        taken = False
        i = 0
        while i < len(tokens):
            chance = r.random()
            if i and chance < 0.035 * heavy:
                out += hesitation(r)
            elif i and chance < 0.050 * heavy:
                out += said(r.choice(FILL).split(), True, r.choice([",", ",", ""]))
            elif i and chance < 0.056 * heavy:
                out += said(r.choice(HARMLESS).split(), False, ",")
            elif chance < 0.085 * heavy and bare(tokens[i]).isalpha() and len(tokens) > i + 1:
                again = tokens[i:i + r.choice([1, 1, 1, 2, 2, 3, 4])]
                # A repeat across a comma would be a list, and one with "not" in it must stay.
                if not any(w[-1] in ",.?!;:" or guard.is_protected(w) or guard.plain(w) == "no" for w in again):
                    out += said(again, True, pause(r)) + (hesitation(r) if r.random() < 0.2 else [])
            elif i and not taken and (chance < 0.10 * heavy or
                                      ALTERNATIVES.get(bare(tokens[i]).lower()) and chance < 0.18 * heavy):
                found = take_back(tokens, i, pool, r)
                if found:
                    # The repeated lead-in was already said once, correctly: that copy is the abandoned one.
                    lead, added = found
                    if lead and len(out) >= lead and not any(d for _, d in out[-lead:]):
                        for k in range(1, lead + 1):
                            out[-k] = (out[-k][0], True)
                        added = added[lead:] + [(w, False) for w in tokens[i - lead:i]]
                    elif lead:
                        added = added[lead:]
                    out += added
                    taken = True
            out.append((tokens[i], False))
            i += 1
    return [w for w, _ in out], [d for _, d in out]
