"""Scores cleaned transcripts of the Voice Arena clips: numbers only, never their text.
Brackets hold 95% ranges.

    clips.py BEFORE.jsonl AFTER.jsonl --manifest FILE --split split.json

There is no list of which words should go, only the text the person wanted. So:

- **to leave out**: words the best editor that may only leave words out would drop, with
  numbers and symbols allowed to be written either way.
- **right**: how many fewer of those there are afterwards, never counting a word in place of a
  needed word that was lost. Dropping a misheard word is not "right": the error is still there.
- **needed words lost**: how many more errors even a perfect editor would be stuck with.

Results on this set are private. Keep them out of git.
"""
import argparse
import json
import pathlib
import random
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "voicearena"))
import ceiling
import score

SMALL = 1e-4  # cheap enough never to change which errors are found


def leftovers(wanted, given):
    """(errors that leaving words out cannot fix, words to leave out)."""
    ceiling.readings.cache_clear()
    total = ceiling.cost(wanted, given, [True] * len(given), forms=True, leave_out=SMALL)
    errors = int(total + 0.5)
    return errors, round((total - errors) / SMALL)


def clip(reference, before, after):
    wanted, first, last = score.words(reference), score.words(before), score.words(after)
    stuck, extra = leftovers(wanted, first)
    stuck_after, extra_after = leftovers(wanted, last)
    dropped, lost = len(first) - len(last), stuck_after - stuck
    right = max(0, min(extra - extra_after, dropped - lost))
    return {"words": len(wanted), "before": score.distance(wanted, first), "after": score.distance(wanted, last),
            "dropped": dropped, "extra": extra, "right": right, "lost": lost}


def interval(rows, parts, whole, rounds=2000):
    """95% range, in percent, of one count (or one less another) out of `whole`. Resamples whole clips."""
    pick, rates = random.Random(0), []
    for _ in range(rounds):
        chosen = pick.choices(rows, k=len(rows))
        counts = [sum(r[part] for r in chosen) for part in parts]
        rates.append(100 * (counts[0] - sum(counts[1:])) / max(1, sum(r[whole] for r in chosen)))
    rates.sort()
    return f"{rates[int(rounds * 0.025)]:.2f} to {rates[int(rounds * 0.975)]:.2f}"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("before", type=pathlib.Path)
    parser.add_argument("after", type=pathlib.Path)
    parser.add_argument("--manifest", type=pathlib.Path, required=True)
    parser.add_argument("--split", type=pathlib.Path, required=True)
    parser.add_argument("--part", action="append", help="dev, held or all; each of them when not given")
    args = parser.parse_args()
    references = {c["id"]: c["reference"] for c in json.loads(args.manifest.read_text())["clips"]}
    before, after = ({r["id"]: r["text"] for r in map(json.loads, p.read_text().splitlines())}
                     for p in (args.before, args.after))
    split = json.loads(args.split.read_text())
    split["all"] = split["dev"] + split["held"]
    for part in args.part or ("dev", "held", "all"):
        rows = [clip(references[i], before[i], after[i]) for i in split[part]]
        t = {k: sum(r[k] for r in rows) for k in rows[0]}
        ranges = {name: interval(rows, *parts) for name, parts in {
            "before": (("before",), "words"), "after": (("after",), "words"), "gain": (("before", "after"), "words"),
            "precision": (("right",), "dropped"), "recall": (("right",), "extra")}.items()}
        print(f"{part}: {len(rows)} clips, {t['words']} words | WER {100 * t['before'] / t['words']:.2f}% ({ranges['before']}) -> "
              f"{100 * t['after'] / t['words']:.2f}% ({ranges['after']}), gain {ranges['gain']} | "
              f"dropped {t['dropped']}, right {t['right']}, needed words lost {t['lost']} | "
              f"precision {t['right'] / max(1, t['dropped']):.1%} ({ranges['precision']}), "
              f"recall {t['right'] / max(1, t['extra']):.1%} ({ranges['recall']}) | "
              f"clips better {sum(r['after'] < r['before'] for r in rows)}, worse {sum(r['after'] > r['before'] for r in rows)}")


if __name__ == "__main__":
    main()
