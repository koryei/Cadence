"""Scores the word marker on sentences with known answers.

    evaluate.py MODEL_DIR --pairs valid.jsonl     precision and recall for each threshold,
                                                  and the threshold that the rule below picks
    evaluate.py MODEL_DIR --adversarial           mistakes on the invented trick sentences

Precision: of the words left out, how many were right to go. Recall: of the words that
should go, how many went. `--adversarial` prints its sentences, which are all invented.

**How the threshold is picked.** For each source, count the words rightly dropped and take away
three for each word wrongly dropped, as a share of the words that should go. The threshold with
the best average over the sources wins. Three, because losing a word the speaker meant is worse
than leaving an "um" in. This was settled before any model of the second version was scored.
"""
import argparse
import collections
import json
import pathlib

import frames
import guard

THRESHOLDS = (0.5, 0.6, 0.7, 0.8, 0.85, 0.9, 0.95, 0.98, 0.99, 0.995)
WRONG_COSTS = 3
TRICKS = {name: pathlib.Path(__file__).with_name(f"{name}.txt") for name in ("adversarial", "adversarial_long")}


def tricks():
    return [dict(zip(("words", "drop"), frames.parse(line)), source=name) for name, path in TRICKS.items()
            for line in path.read_text().splitlines() if line and not line.startswith("#")]


def tally(rows, scores, threshold, guarded=True):
    """Right, wrong and missed words, and the rows with at least one wrong word."""
    right = wrong = missed = 0
    bad = []
    for row, chances in zip(rows, scores):
        gone = (guard.decide(row["words"], chances, threshold) if guarded
                else [c >= threshold for c in chances])
        mistakes = [i for i, (g, d) in enumerate(zip(gone, row["drop"])) if g and d == 0]
        right += sum(g and d == 1 for g, d in zip(gone, row["drop"]))
        missed += sum(d == 1 and not g for g, d in zip(gone, row["drop"]))
        wrong += len(mistakes)
        if mistakes:
            bad.append((row["words"], gone))
    return right, wrong, missed, bad


def worth(right, wrong, missed):
    return (right - WRONG_COSTS * wrong) / max(1, right + missed)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("model", type=pathlib.Path)
    parser.add_argument("--pairs", type=pathlib.Path)
    parser.add_argument("--adversarial", action="store_true")
    parser.add_argument("--show", type=float, help="print the mistakes made at this threshold")
    parser.add_argument("--threads", type=int, default=4)
    args = parser.parse_args()
    import torch  # here, so that the tests need no packages
    import model as marker
    torch.set_num_threads(args.threads)
    tokenizer, network = marker.load(args.model)
    network.eval()
    rows = tricks() if args.adversarial else [json.loads(l) for l in args.pairs.read_text().splitlines()]
    groups = collections.defaultdict(list)
    for row in rows:
        groups[row["source"]].append((row, marker.chances(tokenizer, network, row["words"])))
    if len(groups) > 1:
        groups["all"] = [pair for group in list(groups.values()) for pair in group]
    gains = collections.defaultdict(list)
    print("| Source | Texts | Guard | Threshold | Precision | Recall | Words wrongly dropped | Texts harmed |\n|---|---:|---|---:|---:|---:|---:|---:|")
    for source, pairs in groups.items():
        chosen, scores = zip(*pairs)
        for guarded in (True, False):
            for threshold in THRESHOLDS:
                right, wrong, missed, bad = tally(chosen, scores, threshold, guarded)
                if guarded and source != "all":
                    gains[threshold].append(worth(right, wrong, missed))
                print(f"| {source} | {len(chosen)} | {'on' if guarded else 'off'} | {threshold} | {right / max(1, right + wrong):.2%} | "
                      f"{right / max(1, right + missed):.2%} | {wrong} | {len(bad)} |")
    if args.pairs:
        average = {t: sum(g) / len(g) for t, g in gains.items()}
        print("\nAverage worth: " + ", ".join(f"{t}: {g:.3f}" for t, g in average.items()))
        print(f"Threshold picked: {max(average, key=average.get)}")
    if args.show and args.adversarial:
        for words, gone in tally(*zip(*groups["all"]), args.show)[3]:
            print("-", " ".join(f"~~{w}~~" if g else w for w, g in zip(words, gone)))


if __name__ == "__main__":
    main()
