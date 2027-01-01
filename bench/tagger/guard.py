"""Decides which words may really be left out. The model only makes suggestions.

The model gives every word a number from 0 to 1: how sure it is that the speaker abandoned
that word. This file turns those numbers into a decision. Every rule here can only *keep*
a word the model wanted to drop, so a mistake leaves the text as it was said:

1. **Confidence.** A word goes only when the model is at least `threshold` sure.
2. **Words that carry the meaning never go**: "not", "never", "only", "unless", "hardly",
   every "...n't" and the rest of `ceiling.PROTECTED`. There is no exception.
3. **"No" goes only inside a spoken correction** of two words or more ("no wait"), and only
   together with something before it that was taken back.
4. **Nothing next to a protected word goes, except "um" and "uh".** Without this, dropping
   the words around a "not" would leave it attached to the wrong thing.
5. **A text never disappears.** If nothing would be left, everything stays.

It needs no model and no packages, so the rules are tested on every change.
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "voicearena"))
import ceiling

HESITATIONS = {"um", "uh", "uhm", "umm", "er", "erm", "ah", "hmm", "mm"}
SENTENCE_END = ".?!"


def plain(token):
    return re.sub(r"[^\w]|_", "", token.lower())


def is_protected(token):
    """True for a word that limits or reverses the meaning. "No" is handled on its own."""
    parts = [token, *re.split(r"[-\u2010-\u2015/]", token)]  # "not-so-good" holds a "not"
    return any(plain(part) in ceiling.PROTECTED
               or re.search(r"n['\u2019]t\b", part.lower()) for part in parts)


def no_inside_correction(names, dropped):
    """Places of each "no" that belongs to a cue such as "no wait", dropped as a whole."""
    found = set()
    for i in range(1, len(names)):
        for cue in ceiling.NO_CUES:
            places = range(i, i + len(cue))
            if names[i:i + len(cue)] == cue and all(dropped[p] for p in places) and dropped[i - 1]:
                found.update(p for p in places if names[p] == "no")
    return found


def runs(dropped):
    """Each unbroken stretch of dropped words, as (start, end)."""
    start = None
    for i, gone in enumerate([*dropped, False]):
        if gone and start is None:
            start = i
        elif not gone and start is not None:
            yield start, i
            start = None


def decide(tokens, chances, threshold):
    """For each word, True when it may be left out."""
    if len(tokens) != len(chances):
        raise ValueError(f"{len(tokens)} words but {len(chances)} scores")
    names = [plain(token) for token in tokens]
    sure = [chance >= threshold for chance in chances]  # "not a number" counts as unsure
    allowed_no = no_inside_correction(names, sure)
    fixed = [is_protected(token) or (name == "no" and i not in allowed_no)
             for i, (token, name) in enumerate(zip(tokens, names))]
    dropped = [wanted and not stays for wanted, stays in zip(sure, fixed)]
    for start, end in list(runs(dropped)):
        beside = fixed[max(0, start - 1):start] + fixed[end:end + 1]
        if any(beside):
            for i in range(start, end):
                dropped[i] = names[i] in HESITATIONS
    return [False] * len(tokens) if all(dropped) else dropped


def join(tokens, dropped):
    """The text that is left, with the marks and capitals around each gap put right."""
    kept = []
    for i, token in enumerate(tokens):
        if not dropped[i]:
            opens = i > 0 and dropped[i - 1] and (not kept or kept[-1][-1] in SENTENCE_END)
            kept.append(token[:1].upper() + token[1:] if opens else token)
        elif kept and token[-1] in SENTENCE_END and i + 1 < len(tokens) and not dropped[i + 1]:
            # The gap swallowed the end of a sentence, unless it was the end of an abandoned one.
            continue
        elif kept and token[-1] in SENTENCE_END and i + 1 == len(tokens):
            kept[-1] = kept[-1].rstrip(",;:" + SENTENCE_END) + token[-1]
        elif kept and token[-1] == "," and kept[-1][-1] == ",":
            kept[-1] = kept[-1][:-1]
    return " ".join(kept)


def clean(text, chances, threshold):
    tokens = text.split()
    return join(tokens, decide(tokens, chances, threshold)) if tokens else text
