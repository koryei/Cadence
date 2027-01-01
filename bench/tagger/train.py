"""Trains the word marker on this computer's processor.

    train.py DATA_DIR BASE_MODEL_DIR OUT_DIR [--epochs 1] [--threads 6] [--without SOURCE]
"""
import argparse
import json
import pathlib
import random
import time

import torch

import model as marker

SIZE = 16  # texts at a time


def read(path, without):
    rows = map(json.loads, path.read_text().splitlines())
    return [r for r in rows if r["source"] not in without]


def batches(rows, size, r):
    """Texts of about the same length together, so that little time goes on padding."""
    rows = sorted(rows, key=lambda x: len(x["words"]) + r.random() * 6)
    groups = [rows[i:i + size] for i in range(0, len(rows), size)]
    r.shuffle(groups)
    return groups


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("data", type=pathlib.Path)
    parser.add_argument("base", type=pathlib.Path)
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--epochs", type=int, default=1)
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--rate", type=float, default=1e-4)
    parser.add_argument("--without", action="append", default=[], help="a source to leave out")
    args = parser.parse_args()
    torch.set_num_threads(args.threads)
    torch.set_flush_denormal(True)
    torch.manual_seed(0)
    r = random.Random(0)
    tokenizer, network = marker.load(args.base)
    rows = read(args.data / "train.jsonl", args.without)
    steps = args.epochs * len(batches(rows, SIZE, r))
    decay = torch.optim.AdamW(network.parameters(), lr=args.rate, weight_decay=0.01)
    plan = torch.optim.lr_scheduler.LambdaLR(decay, lambda s: min((s + 1) / 100, max(0.02, 1 - s / steps)))
    started, done, total = time.time(), 0, 0.0
    network.train()
    for epoch in range(args.epochs):
        for group in batches(rows, SIZE, r):
            pieces, places = marker.encode(tokenizer, [x["words"] for x in group], cut=True)
            labels = torch.full(pieces["input_ids"].shape, -100)
            for i, (x, first) in enumerate(zip(group, places)):
                for word, place in first.items():
                    labels[i, place] = -100 if x["drop"][word] is None else x["drop"][word]
            loss = network(**pieces, labels=labels).loss
            loss.backward()
            torch.nn.utils.clip_grad_norm_(network.parameters(), 1.0)
            decay.step()
            plan.step()
            decay.zero_grad()
            done, total = done + 1, total + loss.item()
            if done % 100 == 0:
                print(f"epoch {epoch + 1} step {done}/{steps} loss {total / 100:.4f} {time.time() - started:.0f} s", flush=True)
                total = 0.0
    args.out.mkdir(parents=True, exist_ok=True)
    network.save_pretrained(args.out)
    tokenizer.save_pretrained(args.out)
    print(f"{len(rows)} examples, {steps} steps, {time.time() - started:.0f} s")


if __name__ == "__main__":
    main()
