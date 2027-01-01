"""How low could the word error rate go if cleanup were perfect but not allowed to reword?

    ceiling.py NAME=RESULTS.jsonl ... [--manifest FILE] [--split split.json]

Each column is an editor that can see the answer. It is a limit, not a forecast: a real
editor has to guess. The editors are allowed more and more, from left to right:

- **As written**: no editing. The project's normal word error rate.
- **Strict delete**: may leave out only what the rules name: fillers, words said again
  straight away, and words just before or inside a spoken correction ("no wait").
- **Strict delete + written forms**: may also write numbers and symbols differently
  ("nineteen oh five" for 1905) and join or split words ("set up" for "setup"). No sound
  or meaning changes. This is the closest to Cadence's guardrail.
- **Any delete**: may leave out any word at all, then the same with written forms.
- **Owner's rules**: strict delete + written forms, but never leaving out a word that limits
  or reverses the meaning ("not", "never", "only", "unless"). "No" may go only inside a cue.
- **+ sound-alikes, names**: may also swap a word for one that sounds exactly the same, when
  the right word is a name or a term: capitalised inside a sentence, or with a capital or a
  figure inside it. It assumes every such word is in the personal dictionary or on screen.
- **+ sound-alikes, any**: the same for every word, as if the whole answer were on screen.
- **+ unproven sounds**: also counts a swap when a word has no known pronunciation but the
  spelling is close. It shows how much the pronunciation list could be hiding.
- **+ Near spellings**: any delete, and may also swap a word for one spelled almost the same. This is a
  relaxation: it lets the editor change a word the speech model heard.

The sound-alike columns need `--sounds cmudict.dict`, the CMU Pronouncing Dictionary
(https://github.com/cmusphinx/cmudict, a BSD-style licence). Stress is ignored.

Prints numbers only, never the text, which is CC BY-NC-4.0.
"""
import argparse
import concurrent.futures
import difflib
import functools
import json
import pathlib
import random
import re

import score

ROOT = pathlib.Path(__file__).resolve().parents[2]
COLUMNS = ("as written", "strict delete", "strict delete + written forms", "any delete",
           "any delete + written forms", "+ near spellings")
SWAP_COLUMNS = ("owner's rules", "+ sound-alikes, names", "+ sound-alikes, any", "+ unproven sounds")
STRICT_WRITTEN = 3    # where "strict delete + written forms" sits in a clip's row
FILLERS = {"um", "uh", "er", "erm", "ah", "hmm", "mm", "like", "so", "well", "okay", "ok", "basically",
           "actually", "right", "yeah", "you know", "i mean", "sort of", "kind of"}
CUES = [c.replace(",", "").split() for c in score.RETRACTIONS] + [["no"], ["wait"], ["rather"], ["correction"]]
SYMBOLS = {"dollar", "dollars", "cents", "percent", "point", "dash", "slash", "dot", "at", "hyphen",
           "underscore", "colon", "comma", "period", "hash", "plus", "oh", "and"}
CORRECTION_REACH = 8  # how many words before a cue a correction may take back
LONGEST = 9           # the longest stretch rewritten as one written form

# Words that limit or reverse what a sentence says. An editor may never leave them out.
# Plain words, as score.words() writes them: "don't" is "dont".
PROTECTED = {"not", "never", "none", "nothing", "nobody", "nowhere", "neither", "nor", "cannot", "without",
             "hardly", "barely", "scarcely", "rarely", "seldom", "except", "unless", "until", "only", "but",
             "almost", "nearly", "excluding", "unlikely", "if",
             "dont", "doesnt", "didnt", "isnt", "arent", "wasnt", "werent", "wont", "wouldnt", "cant", "couldnt",
             "shouldnt", "hasnt", "havent", "hadnt", "mustnt", "neednt", "mightnt", "aint", "shant"}
# The spoken corrections that hold a "no", so that "no" may go with them.
NO_CUES = [cue for cue in CUES if "no" in cue and len(cue) > 1] + [
    c.split() for c in ("no sorry", "sorry no", "no actually", "no i mean", "i mean no", "oh no")]

UNITS = {w: i for i, w in enumerate(score.SMALL)}
TENS = {w: i * 10 for i, w in enumerate(score.TENS) if w}


@functools.lru_cache(maxsize=None)
def readings(segment):
    """Every way to write a stretch of words as one string, with numbers as digits."""
    if not segment:
        return frozenset({""})
    out = set()
    for size in range(1, len(segment) + 1):
        for head in chunk(segment[:size]):
            out.update(head + tail for tail in readings(segment[size:]))
    return frozenset(out)


@functools.lru_cache(maxsize=None)
def chunk(piece):
    """One word, or one whole number said in words, as it could be written."""
    plain = tuple(score.AS_CARDINAL.get(w, w) for w in piece)
    value = group = 0
    previous = None
    for word in plain:
        if word in UNITS and previous in (None, "scale", "tens"):
            if previous == "tens" and not 1 <= UNITS[word] <= 9:
                break
            group, previous = group + UNITS[word], "unit"
        elif word in TENS and previous in (None, "scale"):
            group, previous = group + TENS[word], "tens"
        elif word == "hundred" and 1 <= group < 100:
            group, previous = group * 100, "scale"
        elif word in ("thousand", "million") and group:
            value, group, previous = value + group * (1000 if word == "thousand" else 10**6), 0, "scale"
        else:
            break
    else:
        return {str(value + group)}
    if len(piece) > 1:
        return set()
    word = piece[0]
    forms = {word}
    if word in SYMBOLS:
        forms.add("0" if word == "oh" else "")
    for ending in ("st", "nd", "rd", "th"):
        if word.endswith(ending) and word[:-2].isdigit():
            forms.add(word[:-2])
    return forms


def near(a, b):
    """Almost the same spelling: a stand-in for "sounds alike"."""
    return difflib.SequenceMatcher(None, a, b, autojunk=False).ratio() >= 0.6


def strictly_deletable(given):
    """Which words the rules allow an editor to leave out."""
    allowed = [False] * len(given)
    for i in range(len(given)):
        for size in (1, 2):
            if " ".join(given[i:i + size]) in FILLERS:
                allowed[i:i + size] = [True] * len(given[i:i + size])
        for size in range(1, 7):  # the same words again, with up to 2 words between
            first = given[i:i + size]
            for gap in range(3):
                start = i + size + gap
                if len(first) == size and given[start:start + size] == first:
                    allowed[i:start] = [True] * (start - i)
        for cue in CUES:
            if given[i:i + len(cue)] == cue:
                start = max(0, i - CORRECTION_REACH)
                allowed[start:i + len(cue)] = [True] * (i + len(cue) - start)
    return allowed


def meaning_kept(given, allowed):
    """`allowed`, without the words that an editor may never leave out."""
    in_cue = set()
    for i in range(len(given)):
        for cue in NO_CUES:
            if given[i:i + len(cue)] == cue:
                in_cue.update(range(i, i + len(cue)))
    return [ok and word not in PROTECTED and (word != "no" or i in in_cue)
            for i, (word, ok) in enumerate(zip(given, allowed))]


def load_sounds(path):
    """Each word's pronunciations, as strings of sounds without stress."""
    sounds = {}
    for line in path.read_text(encoding="latin-1").splitlines():
        word, _, said = line.split("#")[0].strip().partition(" ")
        plain = re.sub(r"[^a-z0-9]", "", re.sub(r"\(\d+\)$", "", word.lower()))
        if plain and said:
            sounds.setdefault(plain, set()).add(re.sub(r"\d", "", said))
    return sounds


def sound_alikes(wanted, given, sounds, may_swap, unproven=False):
    """Pairs of stretches, one or two words on each side, that are said exactly alike.

    `may_swap` holds the words the editor is supposed to know from the dictionary or the
    screen. A word with no known pronunciation never matches, unless `unproven` is set.
    """
    def said(words):
        options = {""}
        for word in words:
            options = {f"{a} {b}".strip() for a in options for b in sounds.get(word, ())}
        return options
    found = {}
    for i in range(len(wanted)):
        for j in range(i + 1, min(len(wanted), i + 2) + 1):
            if not all(word in may_swap for word in wanted[i:j]):
                continue
            target = said(wanted[i:j])
            for x in range(len(given)):
                for y in range(x + 1, min(len(given), x + 2) + 1):
                    unknown = any(word not in sounds for word in wanted[i:j] + given[x:y])
                    if target & said(given[x:y]) or (
                            unproven and unknown and near("".join(wanted[i:j]), "".join(given[x:y]))):
                        found.setdefault((j, y), set()).add((i, x))
    return found


def names_in(reference):
    """Words that a personal dictionary would plausibly hold: names, products, identifiers."""
    found = set()
    for sentence in re.split(r"(?<=[.!?:])\s+|\n+", reference):
        for place, token in enumerate(sentence.split()):
            inside = re.search(r"[a-z0-9][A-Z]|[A-Za-z]\d|\d[A-Za-z]|[A-Z]{2}", token)
            capital = place > 0 and re.match(r"\W*[A-Z]", token) and not re.match(r"\W*I\b", token)
            if inside or capital:
                found.update(score.words(token))
    return found


def cost(wanted, given, deletable, forms=False, spellings=False, swaps=None, leave_out=0):
    """The fewest word errors left after the best allowed edits.

    `leave_out` is the price of each allowed deletion, for a caller that wants to count them.
    """
    rows, columns = len(wanted), len(given)
    best = [[0] * (columns + 1) for _ in range(rows + 1)]
    joins = written_forms(wanted, given) if forms else {}
    for end, starts in (swaps or {}).items():
        joins[end] = joins.get(end, set()) | starts
    for i in range(rows + 1):
        for j in range(columns + 1):
            if i == j == 0:
                continue
            options = []
            if i:
                options.append(best[i - 1][j] + 1)
            if j:
                options.append(best[i][j - 1] + (leave_out if deletable[j - 1] else 1))
            if i and j:
                a, b = wanted[i - 1], given[j - 1]
                options.append(best[i - 1][j - 1] + (a != b and not (spellings and near(a, b))))
            options += [best[x][y] for x, y in joins.get((i, j), ())]
            best[i][j] = min(options)
    return best[rows][columns]


def written_forms(wanted, given):
    """Pairs of stretches that are the same text, written another way."""
    def spans(words):
        table = {}
        for i in range(len(words)):
            for j in range(i + 1, min(len(words), i + LONGEST) + 1):
                for form in readings(tuple(words[i:j])):
                    if form:
                        table.setdefault(form, []).append((i, j))
        return table
    found, theirs = {}, spans(given)
    for form, places in spans(wanted).items():
        for i, j in places:
            for x, y in theirs.get(form, ()):
                found.setdefault((j, y), set()).add((i, x))
    return found


def relevant(sounds, *texts):
    """Only the pronunciations these texts need, so that little is sent to each process."""
    return {word: sounds[word] for text in texts for word in score.words(text) if word in sounds}


def clip_costs(job):
    reference, text, sounds = job
    wanted, given = score.words(reference), score.words(text)
    strict = strictly_deletable(given)
    everything = [True] * len(given)
    readings.cache_clear()
    row = (len(wanted), score.distance(wanted, given), cost(wanted, given, strict),
           cost(wanted, given, strict, forms=True), cost(wanted, given, everything), cost(wanted, given, everything, forms=True),
           cost(wanted, given, everything, forms=True, spellings=True))
    if not sounds:
        return row
    kept = meaning_kept(given, strict)
    names, anything = names_in(reference), set(wanted)
    swaps = [{}, sound_alikes(wanted, given, sounds, names), sound_alikes(wanted, given, sounds, anything),
             sound_alikes(wanted, given, sounds, anything, unproven=True)]
    return row + tuple(cost(wanted, given, kept, forms=True, swaps=swap) for swap in swaps)


def rate(rows, column):
    return 100 * sum(r[column] for r in rows) / sum(r[0] for r in rows)


def interval(rows, column, rounds=2000):
    """95% range from resampling whole clips."""
    pick = random.Random(0)
    rates = sorted(rate(pick.choices(rows, k=len(rows)), column) for _ in range(rounds))
    return rates[int(rounds * 0.025)], rates[int(rounds * 0.975)]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="*", metavar="NAME=RESULTS.jsonl")
    parser.add_argument("--manifest", type=pathlib.Path, default=ROOT / "vendor/voicearena/manifest.json")
    parser.add_argument("--split", type=pathlib.Path, help='{"dev": [ids], "held": [ids]}')
    parser.add_argument("--sounds", type=pathlib.Path, help="cmudict.dict, to add the sound-alike columns")
    args = parser.parse_args()
    clips = json.loads(args.manifest.read_text())["clips"]
    parts = {"all": {c["id"] for c in clips}}
    if args.split:
        parts |= {k: set(v) for k, v in json.loads(args.split.read_text()).items() if k in ("dev", "held")}
    runs = {"(what was said)": {c["id"]: c["spoken"] for c in clips}}
    for run in args.runs:
        name, path = run.split("=", 1)
        runs[name] = {r["id"]: r["text"] for r in map(json.loads, pathlib.Path(path).read_text().splitlines())}
    sounds = load_sounds(args.sounds) if args.sounds else {}
    columns = COLUMNS + (SWAP_COLUMNS if sounds else ())
    headline = len(COLUMNS) + 1 if sounds else STRICT_WRITTEN
    print("| Run | Clips | " + " | ".join(columns) + f" | 95% range of {columns[headline - 1]} |\n|---|---|"
          + "---:|" * (len(columns) + 1))
    with concurrent.futures.ProcessPoolExecutor(max_workers=8) as pool:
        for name, texts in runs.items():
            jobs = [(c["reference"], texts[c["id"]], relevant(sounds, c["reference"], texts[c["id"]])) for c in clips]
            rows = list(pool.map(clip_costs, jobs, chunksize=4))
            for part, ids in parts.items():
                chosen = [r for r, c in zip(rows, clips) if c["id"] in ids]
                low, high = interval(chosen, headline)
                print(f"| {name} | {part} | " + " | ".join(f"{rate(chosen, i + 1):.2f}%" for i in range(len(columns)))
                      + f" | {low:.2f} to {high:.2f}% |", flush=True)


if __name__ == "__main__":
    main()
