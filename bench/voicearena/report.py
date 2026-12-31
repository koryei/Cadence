"""Scores a Voice Arena run and writes the report: three numbers, per domain, and what failed.

    report.py --name base.en

Reads `vendor/voicearena/manifest.json` and the run's `.jsonl`, prints the report
and writes the same thing to `bench/results/voicearena-<date>.md`.

Every figure comes from those two files. The report names what produced the text,
because a number without that is not evidence of anything.
"""
import argparse
import collections
import json
import pathlib
import textwrap
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import score  # noqa: E402

DOMAINS = ("email", "work_chat", "personal_messaging", "ai_prompt", "docs_notes", "code", "long_form")
CAUSE_ORDER = ("wrong words", "self-correction not applied", "number not formatted",
               "paragraph break differs", "missing terminal punctuation", "other")
SHOW = 10
CUT = 420
WIDTH = 96


def load(name, root):
    manifest = root / "manifest.json"
    results = root / "raw" / f"{name}.jsonl"
    details = root / "raw" / f"{name}.meta.json"
    for path in (manifest, results, details):
        if not path.exists():
            sys.exit(f"{path} is missing. Run extract.py and transcribe.py first.")
    clips = {c["id"]: c for c in json.loads(manifest.read_text())["clips"]}
    heard = {}
    for line in results.read_text().splitlines():
        record = json.loads(line)
        heard[record["id"]] = record
    return clips, heard, json.loads(details.read_text())


def rows_of(clips, heard):
    """One scored row per clip that was transcribed. Every clip stays in the count."""
    return [score.score_clip(clip, heard[clip["id"]]["text"]) for clip in clips.values() if clip["id"] in heard]


def share(part, whole):
    return f"{part / whole:.1%}" if whole else "—"


def table(rows):
    """Per domain, then every clip."""
    out = []
    groups = [(name, [r for r in rows if r["domain"] == name]) for name in DOMAINS]
    groups.append(("**all**", rows))
    for name, group in groups:
        if not group:
            continue
        exact = sum(r["exact"] for r in group)
        clean = sum(r["words_equal"] for r in group)
        fixable = sum(r["fixable"] and not r["exact"] for r in group)
        words = sum(r["words"] for r in group)
        edits = sum(r["edits"] for r in group)
        out.append(f"| {name} | {len(group)} | {exact} | {share(exact, len(group))} | "
                   f"{edits} | {words} | {share(edits, words)} | {share(clean, len(group))} | "
                   f"{fixable} | {share(exact + fixable, len(group))} |")
    return out


def causes(rows):
    counts = collections.Counter(r["cause"] for r in rows if r["cause"])
    failed = sum(counts.values())
    out = ["| Cause | Clips | Of all clips | Of failed clips |", "|---|---:|---:|---:|"]
    for name in sorted(counts, key=lambda c: (-counts[c], CAUSE_ORDER.index(c) if c in CAUSE_ORDER else 99)):
        out.append(f"| {name} | {counts[name]} | {share(counts[name], len(rows))} | {share(counts[name], failed)} |")
    out.append(f"| **failed clips** | **{failed}** | **{share(failed, len(rows))}** | 100.0% |")
    return out, counts


def worst(rows):
    """The clips furthest from the reference: most word errors first, then the longest."""
    ranked = sorted(rows, key=lambda r: (-r["edits"], -len(r["reference"])))
    return ranked[:SHOW]


def cut(text):
    flat = text.replace("\r\n", "\n")
    return flat if len(flat) <= CUT else flat[:CUT] + f" … [{len(flat) - CUT} more characters]"


def retraction_paragraph(kept, only_fault):
    """The sentence about self-corrections, worded for whatever the run found."""
    if not kept:
        told = "No clip contains a phrase that takes something back, so nothing was lost this way."
    elif kept == only_fault:
        told = (f"{kept} clips contain a phrase that takes something back and the text kept it. "
                f"In {'both' if kept == 2 else 'each'} of them that was the only fault, which is what "
                f"the table counts.")
    else:
        told = (f"{kept} clips contain a phrase that takes something back and the text kept it. "
                f"In {only_fault} of them that was the only fault, which is what the table counts; in "
                f"the rest a word was also misheard, so they are counted as wrong words.")
    return told + (" The detector is a list of phrases, not an understanding of the sentence, so it "
                   "finds retractions worded the way people usually word them and can miss others.")


def build(clips, heard, details, wrote):
    rows = rows_of(clips, heard)
    total = len(rows)
    exact = sum(r["exact"] for r in rows)
    any_space = sum(r["any_whitespace"] for r in rows)
    clean = sum(r["words_equal"] for r in rows)
    fixable = sum(r["fixable"] and not r["exact"] for r in rows)
    words = sum(r["words"] for r in rows)
    edits = sum(r["edits"] for r in rows)
    empty = sum(1 for r in rows if not r["text"].strip())
    failures, counts = causes(rows)
    minutes = sum(r["seconds"] for r in rows) / 60
    machine = details["machine"]
    ran = details["what_ran"]

    lines = [
        f"# Voice Arena Zero Edit Rate — {details['started'][:10]}",
        "",
        "The share of the public Voice Arena dictation clips that Cadence's text matches",
        "exactly. Measured to find out what we are trying to beat, not to publish a rank.",
        "",
        "## What produced these numbers, and what did not",
        "",
        f"- **Text from:** {ran['kind']}",
        f"  (`{ran['source_path']}`, git blob `{ran['source_sha1'][:12]}`).",
        "- **Not the shipped engine.** That is `whisper.blood`: Blood 0.0.22 and Metal shaders,",
        "  linked against Apple's Metal and Foundation frameworks. It does not build or run on",
        "  Linux, so the app's own binary could not produce this number here. The errors are in",
        "  [README.md](../voicearena/README.md). Everything below describes the CPU port of the",
        "  engine's rules, on the app's own weights. It is the closest thing to Cadence's accuracy",
        "  that can be measured on this machine, and it is not the app.",
        f"- **Model:** `{pathlib.Path(details['model']['file']).name}`, "
        f"`{details['model']['sha256'][:16]}…`, "
        f"{'the app\'s own base.en weights' if details['model']['is_the_apps_base_en'] else 'NOT the weights the app ships'}.",
        f"- **Machine:** {machine['platform']}, {machine['processors']} processors, {machine['acceleration']},",
        f"  {machine['workers']} worker processes. Python {details['versions']['python']}, "
        f"torch {details['versions']['torch']}.",
        f"- **Clips:** {total} of {len(clips)} in the public test split, "
        f"{len({c['speaker_id'] for c in clips.values()})} speakers, "
        f"{sum(c['duration_seconds'] for c in clips.values()) / 60:.1f} minutes, {len(DOMAINS)} domains.",
        f"- **Decoding:** the accuracy lab's defaults, greedy, unchanged for this set "
        f"(`Options()` in `{ran['source_path']}`).",
        f"- **Run:** started {details['started']}, {wrote} s of wall clock for "
        f"{minutes:.1f} minutes of speech. Nothing about speed is claimed: the figure is here "
        f"only so a reader knows what the measurement cost.",
        f"- **Empty answers:** {empty} clip{'' if empty == 1 else 's'} came back with no text at all.",
        f"- **Data licence:** CC BY-NC-4.0. The recordings and the reference texts stay in",
        f"  `vendor/`, which git ignores. Ten of the 151 references are quoted below, for analysis.",
        "",
        "**The published leaderboard is not this metric.** The 83.5% Voice Arena reports for",
        "Wispr Flow is a 3-of-5 majority of five language-model judges answering \"could this",
        "draft be sent as it is?\". The figure below is exact string equality. It is far stricter,",
        "so it is not a rival's number and must never be set beside one as if the two measured",
        "the same thing.",
        "",
        "## The three numbers",
        "",
        "| Number | Result | What it means |",
        "|---|---:|---|",
        f"| **Exact Zero Edit Rate** | **{exact}/{total} = {share(exact, total)}** | The text equals the "
        "reference character for character, once the whitespace around it is trimmed and a CRLF "
        "file is read as an LF one. A capital letter, a full stop or a paragraph break counts. |",
        f"| **Words-only word error rate** | **{edits}/{words} = {share(edits, words)}** | Words wrong, "
        f"missing or extra, with capital letters, punctuation and whitespace ignored, under the project's "
        f"own word rule. {clean} of {total} clips ({share(clean, total)}) had no word errors at all. |",
        f"| **Formatting-only gap** | **{fixable} clips** | Clips that would match exactly if only "
        f"the writing were fixed, under the stated rule below: the rate would be {share(exact + fixable, total)}. "
        "**An estimate, not a measurement.** |",
        "",
    ]
    lines += [
        f"Counted the way `RivalScoring.swift` counts it, which splits both sides on whitespace and so",
        f"cannot see a paragraph break: {any_space}/{total} = {share(any_space, total)}. That is how a",
        f"run of `RivalBench` on a Mac will score Cadence, and it is {any_space - exact} clips higher than",
        f"the headline. Every one of those is a clip whose only fault is a line break where a space belongs.",
        "",
        "**The formatting estimate's rule.** Both sides are lowercased; punctuation, hyphens and",
        "paragraph breaks are dropped; a number written as a numeral or in words is read the same",
        "(`4,000`, `4000`, `four thousand`, `$4,000`), including decimals (`4.3` / `four point three`),",
        "ordinals (`31st` / `thirty first`) and a number stuck to a letter (`v2` / `v two`). Then the",
        "two sides are compared. Nothing else is forgiven: a date written `1/6` for `January 6`, an",
        "address written `priya dot raman at` for `priya.raman@`, or a mark that changes the meaning",
        "of a sentence all still count as failures. So this figure is a floor for what a real formatter",
        "could achieve, and it says nothing about whether such a formatter can exist or what it costs.",
        "",
        "## By domain",
        "",
        "| Domain | Clips | Exact | Exact ZER | Word errors | Words | Words-only WER | No word errors | Formatting gap | Estimated ZER |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    lines += table(rows)
    lines += [
        "",
        "`Formatting gap` is the number of clips in that row that only the writing spoiled.",
        "`Estimated ZER` adds them to the exact matches and divides by the clips. It is the",
        "same estimate as above, split by domain.",
        "",
        "## What went wrong",
        "",
        "One cause per failed clip, so the counts add up. The rules are tried in this order and",
        "the first that fits wins: a retraction the text kept, a number written another way, wrong",
        "words, a paragraph break in the wrong place, a wrong final mark, then everything else. A clip with",
        "both a wrong word and a missing full stop is counted as wrong words, because that is the",
        "fault a person would have to fix by hand. Rules in [score.py](../voicearena/score.py).",
        "",
    ]
    lines += failures
    other = counts.get("other", 0)
    casing = sum(1 for r in rows if r["cause"] == "other"
                 and r["reference"].lower() == r["text"].lower())
    if other:
        lines += ["", f"Of the {other} clips under `other`, {casing} differ only in capital letters."]
    broken = [r for r in rows if r["cause"] == "paragraph break differs"]
    if broken:
        more = sum(r["text"].count("\n") > r["reference"].count("\n") for r in broken)
        lines += ["", textwrap.fill(
            f"Of the {len(broken)} clips whose paragraph break differs, {more} have more line breaks in "
            f"the text than in the reference and {len(broken) - more} have fewer. The engine starts a new "
            f"line at most sentence ends, where the reference keeps a paragraph going, so a formatter "
            f"would have to decide where a paragraph ends, which is understanding, not punctuation.",
            WIDTH)]
    loops = [r for r in rows if r["longest_run"] >= 5]
    kept = sum(r["retraction"] for r in rows)
    three = [r for r in rows if r["words_equal"] and not r["exact"] and not r["fixable"]]
    lines += [
        "",
        textwrap.fill(retraction_paragraph(kept, counts.get("self-correction not applied", 0)), WIDTH),
        "",
        textwrap.fill(
            f"**Clips without word errors that are still failures.** {len(three)} clips have no word "
            "errors and are not in the formatting gap either. They differ by a mark inside the text, "
            "such as a dropped apostrophe (`account's` against `accounts`) or the colon of a time "
            "(`7:15` against `715`), which the word rule drops before comparing and the formatting "
            "rule keeps. They stay failures rather than being counted as formatting that a formatter "
            "could have fixed.", WIDTH),
        "",
        textwrap.fill(
            f"**Repetition loops.** Clips that repeat one word five or more times in a row: "
            f"{len(loops)} of {total}."
            + (f" The longest is `{max(loops, key=lambda r: r['longest_run'])['id']}`, where one word is "
               f"said {max(r['longest_run'] for r in loops)} times." if loops else "")
            + " That is Whisper's best-known way of going wrong, every one of those words counts as an "
              "extra word, and no formatter removes them.", WIDTH),
    ]
    lines += ["", "## The ten worst clips", "",
              "Most word errors first, then the longest. References and text are shown as they are,", 
              "cut only where marked.", ""]
    for place, row in enumerate(worst(rows), 1):
        lines += [f"### {place}. `{row['id']}` — {row['domain']}, {row['seconds']:.1f} s, "
                  f"{row['cause']} ({row['edits']} word errors)" if row["edits"]
                  else f"### {place}. `{row['id']}` — {row['domain']}, {row['seconds']:.1f} s, {row['cause']}",
                  "", "Reference:", "", "```", cut(row["reference"]), "```", "", "What came out:", "",
                  "```", cut(row["text"]) if row["text"].strip() else "(nothing)", "```", ""]
    lines += [
        "## What this is not",
        "",
        "- **Not the app.** The engine's binary needs Metal and macOS; this is the accuracy lab's",
        "  port of its rules on the CPU. Metal, the 16-bit caches and the float order could all",
        "  change a word, and the port runs one clip at a time where the lab batches clips.",
        "- **Not the app's whole path.** No microphone, no resampling from a device, no hotkey, no",
        "  insertion, no CadenceCleanup. The text here is what the engine rules produce, before",
        "  any tidying. Cadence's own cleanup runs after this point and would change these numbers.",
        f"- **Not a rival's number.** {exact}/{total} is exact string equality. The published",
        "  Zero Edit Rates are five-judge majorities. They are different rulers.",
        "- **Not a speed or memory result.** Nothing about time or memory is measured here.",
        f"- **Not the whole dataset.** Every clip of the public test split, {total} of them, but nothing",
        "  from the training or validation splits, which were not downloaded.",
        "",
    ]
    return "\n".join(lines), rows


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--name", default="base.en")
    parser.add_argument("--root", type=pathlib.Path, default=ROOT / "vendor/voicearena")
    parser.add_argument("--out", type=pathlib.Path, help="default: bench/results/voicearena-<date>.md")
    args = parser.parse_args()

    clips, heard, details = load(args.name, args.root)
    if not complete(clips, heard):
        sys.exit(f"{len(heard)} of {len(clips)} clips have text. Finish transcribe.py first.")
    wrote = int(details.get("wall_seconds") or 0)
    text, rows = build(clips, heard, details, wrote)
    out = args.out or ROOT / "bench/results" / f"voicearena-{details['started'][:10]}.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text)
    print(text)
    print(f"\nReport written to {out}")


def complete(clips, heard):
    return all(clip_id in heard for clip_id in clips)


if __name__ == "__main__":
    main()
