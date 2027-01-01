"""Decides which words may really be left out. The model only makes suggestions.

The model gives every word a number from 0 to 1: how sure it is that the speaker abandoned
that word. This file turns those numbers into a decision. Every rule here can only *keep*
a word the model wanted to drop, so a mistake leaves the text as it was said:

1. **Confidence.** A word goes only when the model is at least `threshold` sure.
2. **Words that carry the meaning never go**: "not", "never", "only", "unless", "hardly",
   every "...n't" and the rest of `ceiling.PROTECTED`. There is no exception.
3. **A spoken correction goes as a pair or not at all.** "No wait", "sorry", "I mean",
   "actually" and the other `TRIGGERS` go only whole, together with the abandoned words just
   before them, and only when something is said in their place. Alone, they stay. And when a
   trigger stays, the words before it stay too: "seven, no wait, eight" never becomes
   "no wait, eight". A plain "no" is not a trigger, so it always stays.
4. **A trigger that points back keeps both sides.** In "the red one, or rather both", "both"
   needs the words before it.
5. **Words that are quoted stay**: "type the word sorry", "a man says um", "between like and as".
6. **Nothing next to a protected word goes, except "um" and "uh"**, or words said again straight
   away ("the the only key"), where the second copy stands in the same place. Without this,
   dropping the words around a "not" would leave it attached to the wrong thing.
7. **A text never disappears.** If nothing would be left, everything stays.

It needs no model and no packages, so the rules are tested on every change.
"""
import functools
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "voicearena"))
import ceiling

HESITATIONS = {"um", "uh", "uhm", "umm", "er", "erm", "ah", "hmm", "mm"}
FILLERS = {"like", "you", "know", "so", "well", "okay", "ok", "right", "yeah", "anyway", "basically",
           "sort", "kind", "of"}  # being dropped as one of these is not being taken back
SENTENCE_END = ".?!"

# What people say to take something back.
TRIGGERS = [cue.split() for cue in (
    "no wait", "wait no", "oh wait", "oh no wait", "no no wait", "wait", "no sorry",
    "sorry no", "oh sorry", "sorry", "i am sorry", "im sorry", "my mistake", "my bad", "i mean",
    "no i mean", "i mean no", "i meant", "i meant to say", "actually", "actually no", "no actually",
    "well actually", "actually wait", "actually make that", "or rather", "rather", "or actually",
    "make that", "no make that", "make it", "scratch that", "no scratch that", "strike that", "correction",
    "hang on", "hold on", "let me rephrase", "let me rephrase that", "let me start over",
    "let me start again", "excuse me", "pardon me", "what am i saying")]
BY_FIRST_WORD = {cue[0]: [c for c in TRIGGERS if c[0] == cue[0]] for cue in TRIGGERS}
# After a trigger, these need the words that came before it.
POINTS_BACK = {"both", "all", "either", "neither", "each", "none", "together", "them", "those", "these",
               "whichever", "also", "too", "and"}
QUOTING = {"word", "words", "phrase", "say", "says", "said", "saying", "type", "typed", "types", "write", "writes",
           "wrote", "spell", "spelled", "called", "translate", "means"}


@functools.lru_cache(maxsize=100_000)
def plain(token):
    return re.sub(r"[^\w]|_", "", token.lower())


@functools.lru_cache(maxsize=100_000)
def is_protected(token):
    """True for a word that limits or reverses the meaning. "No" is handled on its own."""
    parts = [token, *re.split(r"[-\u2010-\u2015/]", token)]  # "not-so-good" holds a "not"
    return any(plain(part) in ceiling.PROTECTED
               or re.search(r"n['\u2019]t\b", part.lower()) for part in parts)


def find_triggers(names):
    """Each spoken correction as (start, end), the longest first, never overlapping.

    Hesitations may stand inside one: "no, um, wait".
    """
    found, i = [], 0
    while i < len(names):
        end = max((match_trigger(names, i, cue) for cue in BY_FIRST_WORD.get(names[i], ())), default=0)
        if end:
            found.append((i, end))
        i = end or i + 1
    return found


def match_trigger(names, start, cue):
    """Where `cue` ends when it is said at `start`, or 0."""
    at = start
    for word in cue:
        while at > start and at < len(names) and names[at] in HESITATIONS:
            at += 1
        if at >= len(names) or names[at] != word:
            return 0
        at += 1
    return at


def is_quoted(tokens, names, start, end):
    """True when words are talked about instead of used: "says um", "between like and as".

    A comma means a pause, not a quote: in "she said, um, that" the "um" may go.
    """
    before = names[start - 1] if start and tokens[start - 1][-1] != "," else ""
    after = names[end] if end < len(names) else ""
    return before in QUOTING or (before == "between" and after == "and")


def keep_quoted(tokens, names, dropped):
    triggers = find_triggers(names)
    places = [(i, i + 1) for i, name in enumerate(names) if name in HESITATIONS | FILLERS] + triggers
    for start, end in places:
        if is_quoted(tokens, names, start, end):
            dropped[start:end] = [False] * (end - start)


def keep_lone_triggers(names, dropped):
    """Rules 3 and 4. Triggers side by side ("sorry, I mean") are judged as one."""
    groups = []
    for start, end in find_triggers(names):
        between = names[groups[-1][1]:start] if groups else ["something"]
        if all(name in HESITATIONS for name in between):
            groups[-1][1] = end
        else:
            groups.append([start, end])
    for start, end in groups:
        first = start
        while first and dropped[first - 1]:
            first -= 1
        took_back = any(names[i] not in HESITATIONS | FILLERS for i in range(first, start))
        what_is_left = (names[i] for i in range(end, len(names)) if not dropped[i] and names[i] not in HESITATIONS)
        replacement = next(what_is_left, "")
        if all(dropped[start:end]) and took_back and replacement and replacement not in POINTS_BACK:
            continue
        for i in range(first if took_back else start, end):
            dropped[i] = dropped[i] and names[i] in HESITATIONS


def said_again(names, start, end):
    """True when the words in this stretch are said again straight after it."""
    words = [name for name in names[start:end] if name not in HESITATIONS]
    return bool(words) and names[end:end + len(words)] == words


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
    dropped = [chance >= threshold for chance in chances]  # "not a number" counts as unsure
    fixed = [is_protected(token) for token in tokens]
    settled = None
    while settled != dropped:  # one rule may keep a word that another rule depended on
        settled = list(dropped)
        in_trigger = {i for start, end in find_triggers(names) for i in range(start, end)}
        for i, name in enumerate(names):
            if fixed[i] or (name == "no" and i not in in_trigger):
                dropped[i] = False
        keep_quoted(tokens, names, dropped)
        keep_lone_triggers(names, dropped)
        for start, end in list(runs(dropped)):
            stays = [i for i in (start - 1, end) if 0 <= i < len(names) and (fixed[i] or names[i] == "no")]
            if stays and not said_again(names, start, end):
                for i in range(start, end):
                    dropped[i] = dropped[i] and names[i] in HESITATIONS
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
