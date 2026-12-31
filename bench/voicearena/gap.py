"""Where a run's word errors come from, and how low they could go without rewording.

    gap.py NAME=RESULTS.jsonl ... [--manifest vendor/voicearena/manifest.json]

The references are what the person meant, tidied up. They are not what was said. So a
speech model with perfect ears still gets "wrong words" here. This tells the parts apart:

- **WER**: the project's rule, from score.py.
- **Numbers**: the part in stretches with a number or a symbol said aloud ("nineteen
  oh five" for 1905, "dot" for a full stop). A rough count: "at" and "point" are also
  ordinary words.
- **To delete**: words that are only extra, such as a false start.
- **Other**: the rest, which is mishearing and rewording.
- **Delete-only limit**: the WER of an editor that knows the reference and may only leave
  words out. Nothing that is forbidden to reword can beat it from this text.
- **Not spoken**: the share of words written that the person never said. An editor that
  only deletes must not raise it. This is the check that catches rewording.

It prints numbers only, never the text, which is CC BY-NC-4.0.
"""
import argparse
import difflib
import json
import pathlib

import score

ROOT = pathlib.Path(__file__).resolve().parents[2]
SYMBOLS = {"million", "oh", "dollar", "dollars", "cents", "percent", "point", "dash", "slash", "dot", "at", "am", "pm"}
NUMBERS = {*score.SMALL, *score.TENS, *score.ORDINALS, *score.AS_CARDINAL, *SYMBOLS} - {""}


def is_number(word):
    return word in NUMBERS or any(c.isdigit() for c in word)


def missing(wanted, given):
    """How many of the `wanted` words cannot be had from `given` by leaving words out."""
    row = [0] * (len(given) + 1)
    for i, word in enumerate(wanted):
        current = [i + 1]
        for j, other in enumerate(given):
            current.append(min(row[j] + (word != other), row[j + 1] + 1, current[j]))
        row = current
    return row[-1]


def parts(wanted, given):
    """(in number stretches, only extra, other) for the words that differ."""
    numbers = extra = other = 0
    for kind, a, b, i, j in difflib.SequenceMatcher(None, wanted, given, autojunk=False).get_opcodes():
        if kind == "equal":
            continue
        size = max(b - a, j - i)
        if any(map(is_number, wanted[a:b] + given[i:j])):
            numbers += size
        elif kind == "insert":
            extra += size
        else:
            other += size
    return numbers, extra, other


def forgiving(text):
    """Words with the writing of numbers forgiven, to compare a text with what was said."""
    return [score.SPELLING.get(w, w) for w in score.formatting_normalised(text.replace("'", "").replace("’", ""))]


def summary(clips, texts):
    total = dict.fromkeys(("words", "edits", "numbers", "extra", "other", "limit", "written", "unsaid"), 0)
    for clip in clips:
        text = texts[clip["id"]]
        wanted, given = score.words(clip["reference"]), score.words(text)
        numbers, extra, other = parts(wanted, given)
        written = forgiving(text)
        for key, value in (("words", len(wanted)), ("edits", score.distance(wanted, given)), ("numbers", numbers),
                           ("extra", extra), ("other", other), ("limit", missing(wanted, given)),
                           ("written", len(written)), ("unsaid", missing(written, forgiving(clip["spoken"])))):
            total[key] += value
    return total


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="+", metavar="NAME=RESULTS.jsonl")
    parser.add_argument("--manifest", type=pathlib.Path, default=ROOT / "vendor/voicearena/manifest.json")
    args = parser.parse_args()
    clips = json.loads(args.manifest.read_text())["clips"]
    runs = {"(what was said)": {c["id"]: c["spoken"] for c in clips}}
    for run in args.runs:
        name, path = run.split("=", 1)
        runs[name] = {r["id"]: r["text"] for r in map(json.loads, pathlib.Path(path).read_text().splitlines())}
    print("| Run | WER | Numbers | To delete | Other | Delete-only limit | Not spoken |\n|---|---:|---:|---:|---:|---:|---:|")
    for name, texts in runs.items():
        t = summary(clips, texts)
        cells = [t[k] / t["words"] for k in ("edits", "numbers", "extra", "other", "limit")] + [t["unsaid"] / max(t["written"], 1)]
        print(f"| {name} | " + " | ".join(f"{c:.2%}" for c in cells) + " |")


if __name__ == "__main__":
    main()
