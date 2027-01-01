"""Scores the word marker on sentences with known answers.

    evaluate.py MODEL_DIR --pairs valid.jsonl     precision and recall for each threshold
    evaluate.py MODEL_DIR --adversarial           mistakes on the invented trick sentences

Precision: of the words left out, how many were right to go. Recall: of the words that
should go, how many went. `--adversarial` prints its sentences, which are all invented.
"""
import argparse
import collections
import json
import pathlib

import frames
import guard

THRESHOLDS = (0.5, 0.8, 0.9, 0.95, 0.98, 0.99, 0.995)
TRICKS = pathlib.Path(__file__).with_name("adversarial.txt")


def tricks():
    lines = [l for l in TRICKS.read_text().splitlines() if l and not l.startswith("#")]
    return [dict(zip(("words", "drop"), frames.parse(line)), source="adversarial") for line in lines]


def tally(rows, scores, threshold, guarded=True):
    """Right, wrong and missed words, and the rows with at least one wrong word."""
    right = wrong = missed = 0
    bad = []
    for row, chances in zip(rows, scores):
        gone = (guard.decide(row["words"], chances, threshold) if guarded
                else [c >= threshold for c in chances])
        mistakes = [i for i, (g, d) in enumerate(zip(gone, row["drop"])) if g and not d]
        right += sum(g and bool(d) for g, d in zip(gone, row["drop"]))
        missed += sum(bool(d) and not g for g, d in zip(gone, row["drop"]))
        wrong += len(mistakes)
        if mistakes:
            bad.append((row["words"], gone))
    return right, wrong, missed, bad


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
    print("| Source | Texts | Guard | Threshold | Precision | Recall | Words wrongly dropped | Texts harmed |\n|---|---:|---|---:|---:|---:|---:|---:|")
    for source, pairs in groups.items():
        chosen, scores = zip(*pairs)
        for guarded in (True, False):
            for threshold in THRESHOLDS:
                right, wrong, missed, bad = tally(chosen, scores, threshold, guarded)
                print(f"| {source} | {len(chosen)} | {'on' if guarded else 'off'} | {threshold} | {right / max(1, right + wrong):.2%} | "
                      f"{right / max(1, right + missed):.2%} | {wrong} | {len(bad)} |")
    if args.show and args.adversarial:
        for words, gone in tally(*zip(*groups["adversarial"]), args.show)[3]:
            print("-", " ".join(f"~~{w}~~" if g else w for w, g in zip(words, gone)))


if __name__ == "__main__":
    main()
