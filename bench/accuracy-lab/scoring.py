"""The benchmark's scoring, ported from BenchCore (WordErrorRate.swift, Accuracy.swift).

`check_against_swift` in test_lab.py holds the examples of the Swift tests.

One addition to the Swift rule: `score` also counts the same text under the older
rule, where a British spelling counted as an error, so that a change of rule and a
change of the engine can never be confused with each other. `kinds` splits the
edits of the older rule into spelling, names and real mistakes, which is how the
lab reports where the errors are.
"""
import math
import pathlib
import re

import numpy as np

ABBREVIATIONS = {"mr": "mister", "mrs": "missus", "dr": "doctor", "st": "saint"}
SMALL = """zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen
fifteen sixteen seventeen eighteen nineteen""".split()
TENS = ["", "", *"twenty thirty forty fifty sixty seventy eighty ninety".split()]


def load_variants():
    """British spelling -> American spelling, from the list the Swift scorer reads."""
    path = pathlib.Path(__file__).resolve().parent.parent / "Sources/BenchCore/Resources/spelling-variants.txt"
    table = {}
    for line in path.read_text().splitlines():
        if line and not line.startswith("#"):
            british, american = line.split("\t")
            table[british] = american
    return table


SPELLING_VARIANTS = load_variants()


def spelled_out(number):
    if number < 20:
        return [SMALL[number]]
    if number < 100:
        head, rest = [TENS[number // 10]], number % 10
    elif number < 1000:
        head, rest = [SMALL[number // 100], "hundred"], number % 100
    else:
        head, rest = [*spelled_out(number // 1000), "thousand"], number % 1000
    return head + (spelled_out(rest) if rest else [])


def words(text, variants=True):
    text = re.sub(r"(?<=\d),(?=\d{3})", "", text.lower())
    text = re.sub(r"[-\u2010-\u2015]", " ", text)
    out = []
    for word in re.sub(r"[^\w\s]|_", "", text).split():
        if word in ABBREVIATIONS:
            out.append(ABBREVIATIONS[word])
        elif word.isascii() and word.isdigit() and int(word) < 1_000_000:
            out += spelled_out(int(word))
        else:
            out.append(SPELLING_VARIANTS.get(word, word) if variants else word)
    return out


def distance(truth, heard):
    row = list(range(len(heard) + 1))
    for i, word in enumerate(truth):
        current = [i + 1]
        for j, other in enumerate(heard):
            current.append(min(row[j] + (word != other), row[j + 1] + 1, current[j] + 1))
        row = current
    return row[-1]


def alignment(truth, heard):
    """[(true word or None, heard word or None)] for one cheapest way to correct the text."""
    table = [list(range(len(heard) + 1))]
    for i, word in enumerate(truth):
        row = [i + 1]
        for j, other in enumerate(heard):
            row.append(min(table[i][j] + (word != other), table[i][j + 1] + 1, row[j] + 1))
        table.append(row)
    i, j, pairs = len(truth), len(heard), []
    while i or j:
        if i and j and table[i][j] == table[i - 1][j - 1] + (truth[i - 1] != heard[j - 1]):
            i, j = i - 1, j - 1
            pairs.append((truth[i], heard[j]))
        elif i and table[i][j] == table[i - 1][j] + 1:
            i -= 1
            pairs.append((truth[i], None))
        else:
            j -= 1
            pairs.append((None, heard[j]))
    return pairs[::-1]


# Words that would look like names once their apostrophe is gone.
CONTRACTIONS = set("""can't don't didn't doesn't isn't aren't wasn't weren't couldn't wouldn't shouldn't
haven't hasn't hadn't won't mustn't shan't let's""".split())


def is_name(word, english):
    """Whether the word the person said is a name or another rare word.

    `english` is a list of ordinary English words; without one, nothing can be
    called a name. Possessives are judged by the word they belong to, so
    "albert's" is a name and "don't" is not.
    """
    if english is None or word in CONTRACTIONS:
        return False
    stem = word.split("'")[0]
    return len(stem) > 1 and stem not in english


def kinds(pairs, english):
    """Splits the edits of the older rule into spelling, name and mistake.

    A pair is a spelling variant when one side is the other's British form. It is
    a name when the word the person said is not in `english`, so names and rare
    words are counted together. An added word cannot be blamed on any true word,
    so it counts as a mistake.
    """
    counts = {"spelling": 0, "name": 0, "mistake": 0}
    for truth, heard in pairs:
        if truth is None:
            counts["mistake"] += 1
        elif truth == heard:
            continue
        elif heard is not None and (SPELLING_VARIANTS.get(truth) == heard or SPELLING_VARIANTS.get(heard) == truth):
            counts["spelling"] += 1
        else:
            counts["name" if is_name(truth, english) else "mistake"] += 1
    return counts


def score(reference, text, english=None):
    """How far `text` is from `reference`.

    `edits` follows the rule of today, with British spellings matched up.
    `plain` is the same count under the older rule, and `kinds` adds up to it.
    """
    truth, heard = words(reference), words(text)
    plain_truth, plain_heard = words(reference, False), words(text, False)
    edits = distance(truth, heard)
    pairs = alignment(plain_truth, plain_heard)
    return {"words": len(truth), "edits": edits, "plain": distance(plain_truth, plain_heard),
            "kinds": kinds(pairs, english),
            "added": sum(t is None for t, _ in pairs), "dropped": sum(h is None for _, h in pairs),
            "last_missing": bool(truth) and distance(truth[:-1], heard) == edits - 1}


def sign_test(better, worse):
    flips = better + worse
    if not flips:
        return 1.0
    return min(1.0, 2 * sum(math.comb(flips, k) for k in range(min(better, worse) + 1)) / 2 ** flips)


def _draws(count):
    # 10,000 draws with a fixed seed, like the Swift code, but with another generator.
    return np.random.default_rng(1).integers(0, count, (10_000, count))


def _sums(scores, key):
    edits, total = (np.array([s[key] for s in scores]) for key in (key, "words"))
    picks = _draws(len(scores))
    low, high = np.percentile(edits[picks].sum(1) / total[picks].sum(1), [2.5, 97.5])
    return edits.sum(), total.sum(), low, high


def summary(scores):
    edits, total, low, high = _sums(scores, "edits")
    kinds_total = {kind: sum(s["kinds"][kind] for s in scores) for kind in ("spelling", "name", "mistake")}
    return {"clips": len(scores), "words": int(total), "edits": int(edits),
            "wer": edits / total, "low": low, "high": high,
            "plain": int(sum(s["plain"] for s in scores)), "kinds": kinds_total,
            "added": sum(s["added"] for s in scores), "dropped": sum(s["dropped"] for s in scores),
            "last_missing": sum(s["last_missing"] for s in scores)}


def paired(before, after):
    a, b, total = (np.array(x) for x in ([s["edits"] for s in before], [s["edits"] for s in after],
                                          [s["words"] for s in before]))
    picks = _draws(len(a))
    low, high = np.percentile((b - a)[picks].sum(1) / total[picks].sum(1), [2.5, 97.5])
    better, worse = int((b < a).sum()), int((b > a).sum())
    return {"better": better, "worse": worse, "p": sign_test(better, worse),
            "change": (b - a).sum() / total.sum(), "low": low, "high": high}
