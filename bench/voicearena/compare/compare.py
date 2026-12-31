"""Scores several models' runs on the same clips and prints a Markdown table of numbers only.

    compare.py --set voicearena --manifest ... --clips ... --baseline base.en runs/*.jsonl

`voicearena` uses the scoring in ../score.py, so its figures can be read beside
the baseline report. `librispeech` uses the accuracy lab's word error rate,
because those references have no capitals or punctuation.

Each model is also compared with the baseline clip by clip. No clip text is
printed: the Voice Arena licence does not allow it to be redistributed.
"""
import argparse
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent), str(HERE.parent.parent / "accuracy-lab")]
import clipset  # noqa: E402
import score  # noqa: E402
import scoring  # noqa: E402


def read(path):
    return {r["id"]: r["text"] for r in map(json.loads, path.read_text().splitlines())}


def score_run(kind, clips, heard):
    missing = [clip for clip, _, _ in clips if clip not in heard]
    if missing:
        raise SystemExit(f"{len(missing)} clips have no result, such as {missing[0]}")
    if kind == "librispeech":
        return [scoring.score(reference, heard[clip]) for clip, _, reference in clips]
    return [{**score.words_only(reference, heard[clip]),
             "exact": score.zero_edit(reference, heard[clip]),
             "any_whitespace": score.zero_edit_any_whitespace(reference, heard[clip]),
             "fixable": score.format_only_fixable(reference, heard[clip]),
             "looped": score.longest_run(heard[clip]) >= 4,
             "empty": not heard[clip].strip()} for clip, _, reference in clips]


def percent(part, whole):
    return f"{100 * part / whole:.1f}%"


def size(meta):
    return f"{meta['weight_bytes'] / 1e6:,.0f} MB" if meta.get("weight_bytes") else "–"


def memory(meta):
    return f"{meta['peak_rss_mb']:,} MB" if meta.get("peak_rss_mb") else "–"


def change(baseline, rows):
    """Word error rate against the baseline, clip by clip, with a 95% interval."""
    result = scoring.paired(baseline, rows)
    return (f"{100 * result['change']:+.1f} ({100 * result['low']:+.1f} to {100 * result['high']:+.1f})",
            f"{result['better']} / {result['worse']}")


def voicearena_table(runs, baseline):
    lines = ["| Run | Exact ZER | Ignoring line breaks | Formatting-only ceiling | Words-only WER | "
             "WER change in points (95%) | Clips better / worse | No word errors | Looped / empty | "
             "Weights | Peak RSS |",
             "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for name, meta, rows in runs:
        count = len(rows)
        total = {key: sum(row[key] for row in rows) for key in ("exact", "any_whitespace", "words", "edits",
                                                              "looped", "empty")}
        ceiling = sum(row["exact"] or row["fixable"] for row in rows)
        clean = sum(row["edits"] == 0 for row in rows)
        delta, split = change(baseline, rows)
        lines.append(
            f"| {name} | {total['exact']} ({percent(total['exact'], count)}) | "
            f"{total['any_whitespace']} ({percent(total['any_whitespace'], count)}) | "
            f"{ceiling} ({percent(ceiling, count)}) | {percent(total['edits'], total['words'])} | "
            f"{delta} | {split} | {clean} ({percent(clean, count)}) | {total['looped']} / {total['empty']} | "
            f"{size(meta)} | {memory(meta)} |")
    return lines


def librispeech_table(runs, baseline):
    lines = ["| Run | WER | WER change in points (95%) | Clips better / worse | Lost clips | Peak RSS |",
             "|---|---:|---:|---:|---:|---:|"]
    for name, meta, rows in runs:
        summary = scoring.summary([{**row, "kinds": row["kinds"]} for row in rows])
        delta, split = change(baseline, rows)
        lost = sum(row["dropped"] >= row["words"] for row in rows)
        lines.append(f"| {name} | {100 * summary['wer']:.2f}% | {delta} | {split} | {lost} | {memory(meta)} |")
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", choices=["voicearena", "librispeech"], required=True)
    parser.add_argument("--manifest", type=pathlib.Path, required=True)
    parser.add_argument("--clips", type=pathlib.Path, required=True)
    parser.add_argument("--split")
    parser.add_argument("--baseline", required=True, help="the run name every other run is compared with")
    parser.add_argument("runs", nargs="+", type=pathlib.Path, help="NAME.jsonl files, in the order of the table")
    args = parser.parse_args()

    clips = clipset.load(args.manifest, args.clips, args.split)
    runs = []
    for path in args.runs:
        details = path.with_suffix(".meta.json")
        meta = json.loads(details.read_text()) if details.exists() else {}
        runs.append((path.stem, meta, score_run(args.set, clips, read(path))))
    baseline = next(rows for name, _, rows in runs if name == args.baseline)
    table = voicearena_table if args.set == "voicearena" else librispeech_table
    print("\n".join(table(runs, baseline)))


if __name__ == "__main__":
    main()
