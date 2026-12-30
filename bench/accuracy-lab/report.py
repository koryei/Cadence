"""Compares runs with today's engine on the same clips.

    report.py BEFORE AFTER... --split tune [--sets clean,noise10] [--by-length] [--show N]
        [--english WORDS.txt]

`--english` is a list of ordinary English words, one per line. With it, the edits
are split into spelling variants, names and rare words, and real mistakes.
Without it every edit that is not a spelling variant counts as a mistake.

The two error rates are the point of the two columns: **WER** matches up British
and American spellings, and **Old rule** is what every figure before 2026-12-30
meant. A run can only be compared with another run under the same rule.
"""
import argparse
import collections
import json
import os
import pathlib

import scoring

# The clips, the model and every result live here. LAB_DIR moves it elsewhere,
# which is handy when several checkouts share one copy of the speech.
LAB = pathlib.Path(
    os.environ.get("LAB_DIR") or pathlib.Path(__file__).resolve().parents[2] / "vendor/accuracy-lab")
LENGTHS = [(0, 2), (2, 4), (4, 8), (8, 14), (14, 21)]
SETS = ("clean", "noise10", "noise5", "quiet12", "quiet20")


def truths():
    out = {}
    accuracy = json.loads((LAB / "clips/accuracy.json").read_text())["clips"]
    for kind in SETS:
        out.update({(kind, c["id"]): c for c in accuracy})
    for kind in ("burst4", "burst2", "bench24"):
        path = LAB / f"clips/{kind}.json"
        if path.exists():
            out.update({(kind, c["id"]): c for c in json.loads(path.read_text())["clips"]})
    return out


def repeats(text):
    """Three times the same one to six words in a row: the best-known way Whisper goes wrong."""
    w = scoring.words(text)
    return any(w[i:i + n] == w[i + n:i + 2 * n] == w[i + 2 * n:i + 3 * n] for n in range(1, 7) for i in range(len(w) - 3 * n + 1))


def load(name, split, truth, english):
    out = {}
    for line in (LAB / f"raw/{name}.{split}.jsonl").read_text().splitlines():
        r = json.loads(line)
        key = r["set"], r["id"]
        clip = truth[key]
        out[key] = r | scoring.score(clip["transcript"], r["text"], english) | {
            "seconds": clip["duration_seconds"], "truth": clip["transcript"], "repeats": repeats(r["text"]),
            "steps": sum(w["steps"] for w in r["windows"]), "ctx": sum(w["ctx"] for w in r["windows"]),
            "lost": not r["text"].strip()}
    return out


HEAD = ("| Run | Clips | Words | WER (95%) | Old rule | Change (95%) | Better / worse | p | Spelling | Names | Mistakes | Lost | Repeats | Steps | Encoder s |\n"
        "|---|---:|---:|---|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|")


def row(label, before, after, english):
    s, p = scoring.summary(after), scoring.paired(before, after)
    change = "" if before is after else f"{100 * p['change']:+.2f} ({100 * p['low']:+.2f} to {100 * p['high']:+.2f})"
    n = len(after)
    names = s['kinds']['name'] if english else "-"
    return (f"| {label} | {n} | {s['words']} | {100 * s['wer']:.2f}% ({100 * s['low']:.2f} to {100 * s['high']:.2f}) | "
            f"{100 * s['plain'] / s['words']:.2f}% | {change} | "
            f"{p['better']} / {p['worse']} | {p['p']:.3f} | {s['kinds']['spelling']} | {names} | {s['kinds']['mistake']} | "
            f"{sum(r['lost'] for r in after)} | {sum(r['repeats'] for r in after)} | {sum(r['steps'] for r in after) / n:.1f} | "
            f"{sum(r['ctx'] for r in after) / n / 50:.1f} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("before")
    parser.add_argument("after", nargs="*")
    parser.add_argument("--split", required=True)
    parser.add_argument("--sets")
    parser.add_argument("--english", type=pathlib.Path, help="ordinary English words, one per line, for the name count")
    parser.add_argument("--by-length", action="store_true")
    parser.add_argument("--total", action="store_true", help="only the row over all sets together")
    parser.add_argument("--show", type=int, default=0, help="print this many of the texts that changed most")
    args = parser.parse_args()
    english = set(args.english.read_text().lower().split()) if args.english else None
    truth = truths()
    runs = {name: load(name, args.split, truth, english) for name in [args.before, *args.after]}
    common = set.intersection(*(set(r) for r in runs.values()))
    if args.sets:
        common = {k for k in common if k[0] in args.sets.split(",")}
    groups = collections.OrderedDict()
    order = sorted(common)
    if not args.total:
        for kind in dict.fromkeys(k[0] for k in order):
            groups[kind] = [k for k in order if k[0] == kind]
        if args.by_length:
            for low, high in LENGTHS:
                groups[f"{low} to {high} s"] = [k for k in order if low <= truth[k]["duration_seconds"] < high]
    groups["all"] = order
    for label, keys in groups.items():
        if not keys or (label == "all" and len(groups) == 2):
            continue
        print(f"\n**{label}**\n\n{HEAD}")
        before = [runs[args.before][k] for k in keys]
        for name, results in runs.items():
            print(row(name, before, before if name == args.before else [results[k] for k in keys], english))
    for name in args.after if args.show else []:
        a, b = runs[args.before], runs[name]
        for k in sorted(common, key=lambda k: a[k]["edits"] - b[k]["edits"])[:args.show]:
            print(f"\n{name} {k} {truth[k]['duration_seconds']} s, errors {a[k]['edits']} -> {b[k]['edits']}\n  true  {b[k]['truth']}"
                  f"\n  today {a[k]['text']!r}\n  now   {b[k]['text'][:600]!r}\n  {[(w['ctx'], w['logprob'], w['least'], w['ratio']) for w in b[k]['windows']]}")


if __name__ == "__main__":
    main()
