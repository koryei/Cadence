#!/usr/bin/env python3
"""Reads one PerfBench comparison and says, clip by clip, whether side B kept side A's text.

  python3 bench/10wh/compare.py RESULTS.json

The tables of PerfBench only count errors. Two engines with the same count can still differ in
text, and words that vanish matter more than words that change, so this lists both.
"""
import json
import statistics
import sys


def pairs(runs, key):
    """Matches the runs of both sides that share the same clip."""
    sides = {"A": {}, "B": {}}
    for run in runs:
        sides[run["side"]][key(run)] = run
    return [(k, sides["A"][k], sides["B"][k]) for k in sides["A"] if k in sides["B"]]


def report_text(title, matched, text, score):
    changed = [(k, a, b) for k, a, b in matched if text(a) != text(b)]
    emptied = [k for k, a, b in matched if text(a).strip() and not text(b).strip()]
    shorter = [k for k, a, b in changed if len(text(b).split()) <= len(text(a).split()) - 2]
    lost_last = [k for k, a, b in matched if score(b).get("lastWordMissing") and not score(a).get("lastWordMissing")]
    print(f"\n{title}: same text on {len(matched) - len(changed)} of {len(matched)} clips. "
          f"Emptied {len(emptied)}, two or more words shorter {len(shorter)}, last word newly missing {len(lost_last)}.")
    for k, a, b in changed[:12]:
        print(f"  {k} (errors {score(a)['errors']['edits']} -> {score(b)['errors']['edits']})")
        print(f"    A: {text(a)}\n    B: {text(b)}")
    if len(changed) > 12:
        print(f"  and {len(changed) - 12} more in the .json")


def main():
    with open(sys.argv[1]) as file:
        results = json.load(file)
    accuracy = results["accuracy"]
    for name in sorted({run["set"] for run in accuracy}):
        matched = pairs([r for r in accuracy if r["set"] == name], lambda r: r["clip"])
        report_text(name, matched, lambda r: r["text"], lambda r: r["score"])
    failed = [f"{r['side']} {r['clip']}: {r['problem']}" for r in accuracy if r.get("problem")]

    speed = [r for r in results["speed"] if r["kind"] == "speed"]
    failed += [f"{r['side']} {r['trace']['clip']}: {r['trace']['problem']}" for r in speed if r["trace"].get("problem")]
    matched = pairs([r for r in speed if r.get("score")], lambda r: (r["trace"]["clip"], r["round"]))
    if matched:
        report_text("speed clips", matched, lambda r: r["trace"].get("heardText") or "", lambda r: r["score"])
    print("\nMilliseconds saved by B on the same clip, release to handed over:")
    for group in dict.fromkeys(r["group"] for r in speed):
        saved = []
        for _, a, b in pairs([r for r in speed if r["group"] == group], lambda r: (r["trace"]["clip"], r["round"])):
            before, after = a["stages"].get("releaseToVisible"), b["stages"].get("releaseToVisible")
            # A draft made during a pause leaves nothing to do at release, so it says nothing here.
            drafted = a["trace"]["app"]["usedDraft"] or b["trace"]["app"]["usedDraft"]
            if before is not None and after is not None and not drafted:
                saved.append(before - after)
        if saved:
            faster = sum(1 for value in saved if value > 0)
            print(f"  {group}: median {statistics.median(saved):.1f}, B faster on {faster} of {len(saved)}")
    print("\nFailures: " + ("none" if not failed else "\n  " + "\n  ".join(failed)))


if __name__ == "__main__":
    main()
