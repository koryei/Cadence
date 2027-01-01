"""Builds the marker's training words: each word with "keep" or "leave out".

    data.py OUT_DIR --disfl-qa DIR --disfluency-speech DIR --invented-scripts DIR

Sources, none of which is an evaluation set of this project:

- **Disfl-QA** (Google Research, CC BY 4.0): questions with a correction added by a person.
- **DisfluencySpeech** (amaai-lab, tagged Apache-2.0): chat with each disfluency marked. Its
  wording comes from the Switchboard corpus, which has its own licence. Settle that before
  shipping a model trained on it. `train.py --without disfluency-speech` leaves it out.
- **Invented** sentences: an earlier generator, plus the frames in `frames.py`.

An example is skipped when the guard would not allow its labels, such as a "not" that was
taken back. So the model is never taught to drop a word that the guard keeps, nor to keep one
that was plainly abandoned.
"""
import argparse
import functools
import importlib
import json
import pathlib
import random
import re
import sys

import frames
import guard

SPOKEN_FILLERS = {"uh", "um", "huh", "ah", "er", "you know", "like", "well", "so", "i mean", "actually",
                  "yeah", "okay", "right"}
MARKUP = re.compile(r"<[^>]*>|\(\(|\)\)|(?<=\s)-+(?=\s|$)|#")
LONGEST = 160


def row(words, drop, source):
    """One example, or None when the guard would not allow its labels."""
    if guard.decide(words, [float(d) for d in drop], 0.5) != list(drop):
        return None
    return {"words": words, "drop": [int(d) for d in drop], "source": source}


def align(said, meant):
    """Which words of `said` were left out to get `meant`, or None when it is not that simple.

    Takes the fewest gaps, and of those the earliest: people abandon the first try.
    """
    a, b = [guard.plain(w) for w in said], [guard.plain(w) for w in meant]

    @functools.lru_cache(maxsize=None)
    def gaps(i, j, in_gap):
        if len(a) - i < len(b) - j:
            return None
        if i == len(a):
            return 0, ()
        leave = gaps(i + 1, j, True)
        best = None if leave is None else (leave[0] + (not in_gap), (True, leave[1]))
        if j < len(b) and a[i] == b[j]:
            keep = gaps(i + 1, j + 1, False)
            if keep is not None and (best is None or keep[0] < best[0]):
                best = keep[0], (False, keep[1])
        return best
    found = gaps(0, 0, False)
    if found is None:
        return None
    out, rest = [], found[1]
    while rest:
        out.append(rest[0])
        rest = rest[1]
    return out


def marked(text):
    """Reads DisfluencySpeech's marks: {F um} is a filler, [ first try + second try ]."""
    words, drop, stack = [], [], []
    text = re.sub(r"(\{[A-Z]\b|[\[\]+}])", r" \1 ", MARKUP.sub(" ", text))
    for token in text.split():
        if token == "[":
            stack.append(["try", len(words)])
        elif token == "+" and stack and stack[-1][0] == "try":
            for i in range(stack[-1][1], len(words)):
                drop[i] = True
            stack[-1][0] = "repair"
        elif token == "]" and stack:
            stack.pop()
        elif re.fullmatch(r"\{[A-Z]", token):
            stack.append([token[1], len(words)])
        elif token == "}" and stack:
            kind, start = stack.pop()
            phrase = " ".join(guard.plain(w) for w in words[start:])
            if kind in "FDE" and (kind == "E" or phrase in SPOKEN_FILLERS):
                for i in range(start, len(words)):
                    drop[i] = True
        elif guard.plain(token):
            words.append(token)
            drop.append(False)
        elif words and words[-1][-1].isalnum() and token[0] in ",.?!":
            words[-1] += token[0]
    return None if stack else (words, drop)


def disfl_qa(folder, part):
    for pair in json.loads((folder / f"{part}.json").read_text()).values():
        said, drop = pair["disfluent"].split(), None
        drop = align(said, pair["original"].split())
        if drop:
            yield row(said, drop, "disfl-qa")
            yield row(pair["original"].split(), [False] * len(pair["original"].split()), "disfl-qa")


def disfluency_speech(folder, part):
    for line in (folder / f"{part}.jsonl").read_text().splitlines():
        found = marked(json.loads(line)["transcript_annotated"])
        if found and found[0]:
            yield row(*found, "disfluency-speech")


def invented(folder, r):
    """The earlier generator's pairs. A figure is written the same way on both sides here,
    because the marker runs before numbers are written."""
    sys.path.insert(0, str(folder))
    vocab, generate = importlib.import_module("vocab"), importlib.import_module("generate")

    def same(slot):
        def both(rand):
            form = slot(rand)[rand.random() < 0.5]
            return form, form
        return both
    vocab.SLOTS = {name: same(slot) for name, slot in vocab.SLOTS.items()}
    for category, count in {"work": 1500, "email": 900, "notes": 1100, "tech": 1500, "numbers": 900, "keep": 1700}.items():
        for pair in generate.make(category, count, r):
            drop = align(pair["said"].split(), pair["meant"].split())
            if drop:
                yield row(pair["said"].split(), drop, "invented")


def roughen(example, r):
    """Speech engines do not always write marks, so some examples lose theirs."""
    if r.random() < 0.3:
        example = dict(example, words=[w.strip(".,?!;:\u2026") or w for w in example["words"]])
    return example


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--disfl-qa", type=pathlib.Path, required=True)
    parser.add_argument("--disfluency-speech", type=pathlib.Path, required=True)
    parser.add_argument("--invented-scripts", type=pathlib.Path, required=True)
    args = parser.parse_args()
    sys.setrecursionlimit(10000)
    r = random.Random(20270101)
    made = [*invented(args.invented_scripts, r), *(row(*frames.example(r), "frames") for _ in range(6000))]
    r.shuffle(made)
    parts = {
        "train": [*disfl_qa(args.disfl_qa, "train"), *disfluency_speech(args.disfluency_speech, "train"), *made[800:]],
        "valid": [*disfl_qa(args.disfl_qa, "dev"), *disfluency_speech(args.disfluency_speech, "validation"), *made[:800]],
    }
    args.out.mkdir(parents=True, exist_ok=True)
    for name, rows in parts.items():
        rows = [roughen(x, r) for x in rows if x and 0 < len(x["words"]) <= LONGEST]
        (args.out / f"{name}.jsonl").write_text("".join(json.dumps(x) + "\n" for x in rows))
        for source in sorted({x["source"] for x in rows}):
            chosen = [x for x in rows if x["source"] == source]
            print(f"{name} {source}: {len(chosen)} examples, {sum(map(sum, (x['drop'] for x in chosen)))} words to leave out, "
                  f"{sum(not any(x['drop']) for x in chosen)} with nothing to leave out")


if __name__ == "__main__":
    main()
