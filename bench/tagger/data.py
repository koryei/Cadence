"""Builds the marker's training words: each word with "keep" or "leave out".

    data.py OUT_DIR --ami DIR --oasst FILE --invented-scripts DIR --never manifest.json

Every source has a clean licence, and README.md names each one:

- **AMI Meeting Corpus** (CC BY 4.0): real people talking without a script, with each stumble
  marked by hand. Whole turns are joined into long dictations.
- **OpenAssistant** (Apache-2.0): messages written by volunteers. `rambling.py` adds stumbles.
  Only the people's own messages are used, not the answers, which may hold another AI's text.
- **Invented**: whole dictations (`paragraphs.txt`), single sentences (`frames.py`) and an
  earlier generator.

`--never` names evaluation clips. Any example that shares eight words in a row with one, or that
holds a whole trick sentence, is thrown away. Only the count is printed.

Where the guard would not allow a label, the word is taught as "keep" if it is a spoken
correction, and is not taught at all otherwise. So the model is never taught to drop a word
that the guard keeps, nor to keep one that was plainly abandoned.
"""
import argparse
import concurrent.futures
import functools
import gzip
import hashlib
import importlib
import json
import pathlib
import random
import re
import sys
import xml.etree.ElementTree as ElementTree

import evaluate
import frames
import guard
import rambling

LONGEST = 220
SHARED = 8  # this many words in a row shared with an evaluation clip rules an example out
# AMI meetings kept apart for choosing the threshold. None of their speakers is in training.
AMI_VALID = ("ES2008", "IS1009", "TS3007")
NITE = "{http://nite.sourceforge.net/}"
AMI_FILLERS = {"like", "you know", "sort of", "kind of"}
AMI_KINDS = {"1": "delete", "2": "disrupt", "3": "marker", "4": "editing", "5": "hesitation", "6": "insert",
             "12": "repeat", "13": "replace", "14": "restart", "15": "slip", "16": "stutter", "19": "abandoned"}


def row(words, drop, source):
    """One example. A label the guard would not allow is changed: see the top of this file."""
    allowed = guard.decide(words, [float(d) for d in drop], 0.5)
    in_trigger = {i for start, end in guard.find_triggers([guard.plain(w) for w in words]) for i in range(start, end)}
    labels = [1 if ok else 0 if not d or i in in_trigger else None for i, (d, ok) in enumerate(zip(drop, allowed))]
    return {"words": list(words), "drop": labels, "source": source}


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


def ami_speaker(folder, name):
    """One person's words in one meeting: {word id: place}, the words, and which to leave out.

    A half-said word ("w-") has no text here: a speech engine hardly ever writes one.
    """
    places, words = {}, []
    for element in ElementTree.parse(folder / "words" / f"{name}.words.xml").getroot():
        text = (element.text or "").strip() if element.tag == "w" else ""
        places[element.get(NITE + "id")] = len(words)
        if element.get("punc") and words and words[-1]:
            words[-1] += text
            words.append("")
        else:
            words.append("" if element.get("punc") else text.replace("_", " ").strip())
    drop = [False] * len(words)

    def spans(element):
        for child in element.iter(NITE + "child"):
            ids = re.findall(r"id\(([^)]*)\)", child.get("href"))
            yield places[ids[0]], places[ids[-1]] + 1

    def kind(element):
        for pointer in element.findall(NITE + "pointer"):
            if pointer.get("role") == "dsfl-type":
                return AMI_KINDS.get(re.search(r"dsfl_(\d+)", pointer.get("href")).group(1))
        return None

    def visit(element, parent):
        this = kind(element)
        found = list(spans(element))
        phrase = " ".join(guard.plain(w) for a, b in found for w in words[a:b] if guard.plain(w))
        gone = (this in {"hesitation", "disrupt"} or this == "marker" and phrase in AMI_FILLERS
                or this == "editing" or this == "abandoned" and parent in {"repeat", "replace", "restart", "insert", "delete"})
        for start, end in found:
            for i in range(start, end):
                if this in {"slip", "stutter"} and end - start == 1:
                    words[i] = ""
                elif gone:
                    drop[i] = True
        for child in element.findall("dsfl"):
            visit(child, this)
    for element in ElementTree.parse(folder / "disfluency" / f"{name}.disfluency.xml").getroot():
        visit(element, None)
    return places, words, drop


def ami(folder, part, r):
    """Long stretches of one person talking, several turns joined together."""
    for path in sorted((folder / "disfluency").glob("*.disfluency.xml")):
        name = path.name.replace(".disfluency.xml", "")
        if name.startswith(AMI_VALID) != (part == "valid"):
            continue
        places, words, drop = ami_speaker(folder, name)
        said, gone, wanted = [], [], r.randint(8, 150)
        for segment in ElementTree.parse(folder / "segments" / f"{name}.segments.xml").getroot():
            for child in segment.findall(NITE + "child"):
                ids = re.findall(r"id\(([^)]*)\)", child.get("href"))
                here = [i for i in range(places[ids[0]], places[ids[-1]] + 1) if guard.plain(words[i])]
                if len(here) < 4:  # "yeah", "okay": an answer, not dictation
                    continue
                for i in here:
                    for token in words[i].split():
                        said.append(token)
                        gone.append(drop[i])
            if len(said) >= wanted:
                yield row(said[:LONGEST], gone[:LONGEST], "ami")
                said, gone, wanted = [], [], r.randint(8, 150)
        if len(said) >= 8:
            yield row(said[:LONGEST], gone[:LONGEST], "ami")


def oasst(path, part):
    """People's own English messages. Short ones from one conversation are joined."""
    threads = {}
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for message in map(json.loads, lines):
            text = message["text"]
            if (message["lang"] == "en" and message["role"] == "prompter" and not message["synthetic"]
                    and not message["deleted"] and text.isascii() and not re.search(r"[`*#|{}<>\[\]\\=_]|https?:|\n\s*(\d+[.)]|-)", text)):
                threads.setdefault(message["message_tree_id"], []).append(" ".join(text.split()))
    for name, texts in sorted(threads.items()):
        if (int(hashlib.sha256(name.encode()).hexdigest(), 16) % 20 == 0) != (part == "valid"):
            continue
        joined = []
        for text in dict.fromkeys(texts):
            joined.append(text if text[-1] in ".?!" else text + ".")
            if sum(len(t.split()) for t in joined) >= 40:
                yield " ".join(joined)
                joined = []
        if joined:
            yield " ".join(joined)


def rambled(texts, source, r):
    """Each text spoken badly, and about a third of them once more left clean."""
    pool = rambling.nouns(texts)
    others = [s for text in texts for s in rambling.sentences(text) if len(s) > 3]
    for text in texts:
        filled = rambling.fill(text, r)
        if not 4 <= len(filled.split()) <= 150:
            continue
        yield row(*rambling.ramble(filled, others, pool, r, r.choice([0.4, 0.8, 1.2])), source)
        if r.random() < 0.35:
            yield row(filled.split(), [False] * len(filled.split()), source)


def dictations(part, count, r):
    """Invented whole dictations, a few sentences of one or two of them at a time."""
    made = []
    for _ in range(count):
        chosen = []
        for text in r.sample(rambling.paragraphs(part), r.choice([1, 1, 2])):
            lines = re.split(r"(?<=[.?!]) ", text)
            start = r.randrange(len(lines))
            chosen += lines[start:start + r.randint(2, 6)]
        if r.random() < 0.3:  # a sentence full of traps, meant word for word
            chosen.insert(r.randrange(len(chosen) + 1), r.choice(frames.MEANT))
        made.append(" ".join(chosen))
    return made


def spoken(words):
    """The words alone, without marks and capitals."""
    return " ".join(name for name in map(guard.plain, words) if name)


def stretches(words):
    names = spoken(words).split()
    return {tuple(names[i:i + SHARED]) for i in range(len(names) - SHARED + 1)}


def without_exam(rows, clips, tricks):
    """Leaves out every example that shares words with an evaluation clip, or holds a trick sentence."""
    seen = set().union(*(stretches(clip[key].split()) for clip in clips for key in ("reference", "spoken")))
    trick = re.compile("|".join(rf"\b{spoken(words)}\b" for words in tricks))
    return [x for x in rows if not stretches(x["words"]) & seen and not trick.search(spoken(x["words"]))]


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
    parser.add_argument("--ami", type=pathlib.Path, required=True)
    parser.add_argument("--oasst", type=pathlib.Path, required=True)
    parser.add_argument("--invented-scripts", type=pathlib.Path, required=True)
    parser.add_argument("--never", type=pathlib.Path, required=True, help="manifest of the evaluation clips")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ProcessPoolExecutor(max_workers=2) as pool:  # the two parts share nothing
        for report in pool.map(build, [args, args], ["train", "valid"]):
            print(report)


def build(args, part):
    """Writes one part and returns what it holds, in numbers."""
    sys.setrecursionlimit(10000)
    r = random.Random(f"20270101 {part}")
    train = part == "train"
    rows = [*(x for _ in range(3 if train else 1) for x in ami(args.ami, part, r)),  # cut elsewhere each time
            *rambled(list(oasst(args.oasst, part)), "oasst", r),
            *rambled(dictations(part, 6000 if train else 500, r), "dictations", r)]
    if train:
        rows += [*(row(*frames.example(r), "frames") for _ in range(5000)), *invented(args.invented_scripts, r)]
    rows = [roughen(x, r) for x in rows if 0 < len(x["words"]) <= LONGEST]
    found = len(rows)
    rows = without_exam(rows, json.loads(args.never.read_text())["clips"], [x["words"] for x in evaluate.tricks()])
    (args.out / f"{part}.jsonl").write_text("".join(json.dumps(x) + "\n" for x in rows))
    report = [f"{part}: {found - len(rows)} of {found} examples left out for sharing text with an evaluation clip or a trick sentence"]
    for source in sorted({x["source"] for x in rows}):
        chosen = [x["drop"] for x in rows if x["source"] == source]
        report.append(f"{part} {source}: {len(chosen)} examples, {sum(map(len, chosen))} words, "
                      f"{sum(d.count(1) for d in chosen)} to leave out, {sum(d.count(None) for d in chosen)} not taught, "
                      f"{sum(1 not in d for d in chosen)} examples with nothing to leave out")
    return "\n".join(report)


if __name__ == "__main__":
    main()
