"""Scores saved Voice Arena transcripts before and after the app tidies them.

    compare.py DATA_FOLDER BEFORE.jsonl AFTER.jsonl [--show]

DATA_FOLDER holds manifest.json. The two files come from TidyTranscripts, so
nothing is transcribed again. The rules are the ones in score.py.

The clips that got worse matter most: --show prints them. The reference texts are
CC BY-NC-4.0, so that output stays out of the repository.
"""
import json
import pathlib
import sys

import score


def texts(path):
    return {r["id"]: r["text"] for r in map(json.loads, pathlib.Path(path).read_text().splitlines())}


def summary(name, rows):
    exact = sum(r["exact"] for r in rows)
    loose = sum(r["any_whitespace"] for r in rows)
    edits, words = sum(r["edits"] for r in rows), sum(r["words"] for r in rows)
    clean = sum(r["words_equal"] for r in rows)
    return (f"{name:7} exact {exact}/{len(rows)} = {exact / len(rows):.1%}   ignoring line breaks {loose}   "
            f"word errors {edits}/{words} = {edits / words:.2%}   clips without word errors {clean}")


def main():
    show = "--show" in sys.argv
    folder, before, after = [a for a in sys.argv[1:] if a != "--show"]
    clips = json.loads((pathlib.Path(folder) / "manifest.json").read_text())["clips"]
    before, after = texts(before), texts(after)
    pairs = [(score.score_clip(c, before[c["id"]]), score.score_clip(c, after[c["id"]])) for c in clips]
    print(summary("before", [b for b, _ in pairs]))
    print(summary("after", [a for _, a in pairs]))

    worse = [(b, a) for b, a in pairs if a["edits"] > b["edits"] or (b["exact"] and not a["exact"])
             or (b["any_whitespace"] and not a["any_whitespace"])]
    better = [(b, a) for b, a in pairs if a["edits"] < b["edits"] or (a["exact"] and not b["exact"])]
    print(f"better {len(better)}: {' '.join(a['id'] for _, a in better)}")
    print(f"worse  {len(worse)}: {' '.join(a['id'] for _, a in worse)}")
    if show:
        for b, a in worse:
            print(f"\n{a['id']}: word errors {b['edits']} -> {a['edits']}")
            for label, text in (("wanted", a["reference"]), ("before", b["text"]), ("after", a["text"])):
                print(f"  {label}: {text!r}")


if __name__ == "__main__":
    main()
