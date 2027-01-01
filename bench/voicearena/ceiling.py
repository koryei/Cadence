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
- **+ Near spellings**: may also swap a word for one spelled almost the same. This is a
  relaxation: it lets the editor change a word the speech model heard.

Prints numbers only, never the text, which is CC BY-NC-4.0.
"""
import argparse
import concurrent.futures
import difflib
import functools
import json
import pathlib
import random

import score

ROOT = pathlib.Path(__file__).resolve().parents[2]
COLUMNS = ("as written", "strict delete", "strict delete + written forms", "any delete",
           "any delete + written forms", "+ near spellings")
FILLERS = {"um", "uh", "er", "erm", "ah", "hmm", "mm", "like", "so", "well", "okay", "ok", "basically",
           "actually", "right", "yeah", "you know", "i mean", "sort of", "kind of"}
CUES = [c.replace(",", "").split() for c in score.RETRACTIONS] + [["no"], ["wait"], ["rather"], ["correction"]]
SYMBOLS = {"dollar", "dollars", "cents", "percent", "point", "dash", "slash", "dot", "at", "hyphen",
           "underscore", "colon", "comma", "period", "hash", "plus", "oh", "and"}
CORRECTION_REACH = 8  # how many words before a cue a correction may take back
LONGEST = 9           # the longest stretch rewritten as one written form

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


def cost(wanted, given, deletable, forms=False, spellings=False):
    """The fewest word errors left after the best allowed edits."""
    rows, columns = len(wanted), len(given)
    best = [[0] * (columns + 1) for _ in range(rows + 1)]
    joins = written_forms(wanted, given) if forms else {}
    for i in range(rows + 1):
        for j in range(columns + 1):
            if i == j == 0:
                continue
            options = []
            if i:
                options.append(best[i - 1][j] + 1)
            if j:
                options.append(best[i][j - 1] + (0 if deletable[j - 1] else 1))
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


def clip_costs(job):
    reference, text = job
    wanted, given = score.words(reference), score.words(text)
    strict = strictly_deletable(given)
    everything = [True] * len(given)
    readings.cache_clear()
    return (len(wanted), score.distance(wanted, given), cost(wanted, given, strict),
            cost(wanted, given, strict, forms=True), cost(wanted, given, everything), cost(wanted, given, everything, forms=True),
            cost(wanted, given, everything, forms=True, spellings=True))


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
    args = parser.parse_args()
    clips = json.loads(args.manifest.read_text())["clips"]
    parts = {"all": {c["id"] for c in clips}}
    if args.split:
        parts |= {k: set(v) for k, v in json.loads(args.split.read_text()).items() if k in ("dev", "held")}
    runs = {"(what was said)": {c["id"]: c["spoken"] for c in clips}}
    for run in args.runs:
        name, path = run.split("=", 1)
        runs[name] = {r["id"]: r["text"] for r in map(json.loads, pathlib.Path(path).read_text().splitlines())}
    print("| Run | Clips | " + " | ".join(COLUMNS) + " | 95% range of strict + written |\n|---|---|" + "---:|" * 7)
    with concurrent.futures.ProcessPoolExecutor(max_workers=8) as pool:
        for name, texts in runs.items():
            rows = list(pool.map(clip_costs, [(c["reference"], texts[c["id"]]) for c in clips], chunksize=4))
            for part, ids in parts.items():
                chosen = [r for r, c in zip(rows, clips) if c["id"] in ids]
                low, high = interval(chosen, 3)
                print(f"| {name} | {part} | " + " | ".join(f"{rate(chosen, i):.2f}%" for i in range(1, 7))
                      + f" | {low:.2f} to {high:.2f}% |", flush=True)


if __name__ == "__main__":
    main()
