"""Runs the word marker over transcripts, then the guard.

    mark.py MODEL_DIR IN.jsonl OUT.jsonl --threshold 0.95 [--threads 1]

IN has an "id" and a "text" on each line, straight from the speech engine and before numbers
are written. OUT has the same lines with the text that is left. Prints sizes and times only.
"""
import argparse
import json
import pathlib
import statistics
import time

import torch

import guard
import model as marker


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("model", type=pathlib.Path)
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--threshold", type=float, required=True)
    parser.add_argument("--threads", type=int, default=1)
    args = parser.parse_args()
    torch.set_num_threads(args.threads)
    tokenizer, network = marker.load(args.model)
    network.eval()
    rows = [json.loads(line) for line in args.source.read_text().splitlines()]
    marker.chances(tokenizer, network, ["warm", "up"])
    times = []
    with args.out.open("w") as out:
        for row in rows:
            started = time.perf_counter()
            text = guard.clean(row["text"], marker.chances(tokenizer, network, row["text"].split()), args.threshold)
            times.append(1000 * (time.perf_counter() - started))
            out.write(json.dumps({"id": row["id"], "text": text}) + "\n")
    times.sort()
    size = sum(p.numel() for p in network.parameters())
    print(f"{size / 1e6:.1f} million weights, {marker.megabytes(args.model):.0f} MB; {len(rows)} texts on {args.threads} "
          f"thread(s): median {statistics.median(times):.1f} ms, 95th percentile {times[int(len(times) * 0.95)]:.1f} ms")


if __name__ == "__main__":
    main()
