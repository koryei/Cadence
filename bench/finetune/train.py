"""Trains the LoRA and stops by itself when the gate or the budget says so.

    train.py --model ggml-small.en.bin --template ggml-small.en-q8_0.bin --data windows --out run

It runs the same on a processor and on a rented GPU. In `run`, it leaves:

- `log.jsonl` and `texts-STEP.json`: every checkpoint with its scores, and what it wrote
- `HALTED.json`: only if the gate stopped the run, with the reasons
- `lora.pt` and `ggml-tuned-q8_0.bin`: the best checkpoint that passed the gate. If none
  passed, there are none.

The Voice Arena clips are never here. They are scored once, afterwards, on our own computer.
"""
import argparse
import json
import math
import pathlib
import random
import sys
import time

import numpy as np
import torch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import gate  # noqa: E402
import ggml_file  # noqa: E402
from tuned import MOST_TOKENS, RATE, Tuned, load_pcm, ref  # noqa: E402

# The approved sources, and how often a training window is drawn from each. Drawn by source
# and not by window, because AMI has many short windows and would crowd out the others.
MIX = {"ami": 0.25, "libritts": 0.5, "synthetic": 0.25}
SILENCE_SHARE = 0.03
WINDOW = 30.0


def load(folder, part):
    rows = []
    for path in sorted(folder.glob(f"*.{part}.jsonl")):
        sound = load_pcm(path.with_suffix(".pcm"))
        for row in map(json.loads, path.read_text().splitlines()):
            if row["source"] not in MIX:
                raise SystemExit(f"{path}: {row['source']} is not approved for training")
            row["pcm"] = sound[row["at"]:row["at"] + row["samples"]]
            rows.append(row)
    if not rows:
        raise SystemExit(f"no {part} windows in {folder}")
    return rows


def hiss(r, seconds):
    """A room without speech: noise at a random loudness, sometimes nearly none."""
    noise = r.normal(size=int(seconds * RATE))
    if r.random() < 0.5:  # duller, like a fan
        noise = np.convolve(noise, np.ones(8) / 8, "same")
    return (noise / noise.std() * 32767 * 10 ** (r.uniform(-75, -35) / 20)).astype(np.int16)


def roughen(r, pcm):
    """Another loudness, and often some background noise, because our clips are cleaner than life."""
    sound = pcm.astype(np.float32) * 10 ** (r.uniform(-14, 2) / 20)
    if r.random() < 0.5:
        level = max(1.0, float(np.sqrt((sound ** 2).mean()))) * 10 ** (-r.uniform(12, 40) / 20)
        sound += r.normal(size=len(sound)).astype(np.float32) * level
    return np.clip(sound, -32768, 32767).astype(np.int16)


def validation(folder, limit):
    """The same number of clips from each source, always the same ones, and some without speech."""
    rows, chosen = load(folder, "validation"), []
    for source in sorted({row["source"] for row in rows}):
        some = [row for row in rows if row["source"] == source]
        random.Random(0).shuffle(some)
        chosen += some[:limit]
    r = np.random.default_rng(0)
    quiet = [{"id": f"silence-{i}", "source": "silence", "said": "", "meant": "", "pcm": hiss(r, 2 + i % 9)} for i in range(max(4, limit // 10))]
    return chosen + quiet


def score_all(model, records, batch):
    model.on, texts = model.on, {}
    order = sorted(records, key=lambda row: len(row["pcm"]))  # similar lengths together finish together
    for at in range(0, len(order), batch):
        some = order[at:at + batch]
        texts |= zip((row["id"] for row in some), model.transcribe([row["pcm"] for row in some], batch))
    return texts


def show(name, clips):
    line = "  ".join(f"{source}: unsaid {s['unsaid']:.2%} WER {s['wer']:.2%} lost {s['lost']:.2%}" if source != "silence"
                     else f"silence: {s['unsaid_words']} words" for source, s in gate.summary(clips).items())
    print(f"{name}  {line}", flush=True)


def train(args, spent=lambda: 0.0, saved=lambda: None):
    """`spent` gives the dollars used so far, `saved` is called when files should be kept."""
    args.out.mkdir(parents=True, exist_ok=True)
    device = "cuda" if torch.cuda.is_available() else "cpu"
    torch.manual_seed(0)
    model = Tuned(args.model, args.rank, device)
    records, rows = validation(args.data, args.validate), load(args.data, "train")
    for row in rows:
        row["target"] = model.target(row["sentences"], row["cut"])
        if row["sentences"] and row["sentences"][-1][1] > WINDOW + 0.05:
            raise SystemExit(f"{row['id']}: a sentence goes past the end of the window")
        row["pcm"] = row["pcm"][:int(WINDOW * RATE)]  # only silence can be behind it
    usable = [row for row in rows if len(row["target"]) <= MOST_TOKENS and row["sentences"]]
    if args.plant:  # for the test: teach it to add a word, and see whether the gate notices
        for row in usable:
            row["target"] = model.target([[a, b, "Honestly, " + text] for a, b, text in row["sentences"]], row["cut"])
    print(f"{device}: {len(usable)} of {len(rows)} training windows, {len(records)} validation clips, "
          f"{sum(p.numel() for p in model.parameters()):,} numbers to train", flush=True)

    model.on = False
    base_texts = score_all(model, records, args.batch)
    model.on = True
    gate.self_test(records, base_texts)
    base = gate.measure(records, base_texts)
    show("start", base)
    keep = lambda step, texts: (args.out / f"texts-{step}.json").write_text(json.dumps(texts))  # to see what changed
    keep(0, base_texts)
    log = (args.out / "log.jsonl").open("w")
    log.write(json.dumps({"step": 0, **gate.summary(base)}) + "\n")

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=0.01)
    schedule = torch.optim.lr_scheduler.LambdaLR(optimizer, lambda step: min(
        (step + 1) / args.warmup, 0.1 + 0.45 * (1 + math.cos(math.pi * min(1, step / args.steps)))))
    sources = sorted({row["source"] for row in usable})
    order, r, noise, best, losses = {s: [] for s in sources}, random.Random(0), np.random.default_rng(1), None, []
    halted, began = None, time.time()
    for step in range(1, args.steps + 1):
        pcms, targets = [], []
        while len(pcms) < args.batch:
            if r.random() < SILENCE_SHARE:
                pcms.append(hiss(noise, r.uniform(1, 20)))
                targets.append(model.target([], None))
                continue
            source, = r.choices(sources, [MIX[s] for s in sources])
            if not order[source]:  # every window of a source is used once before any is used again
                some = [row for row in usable if row["source"] == source]
                order[source] = r.sample(some, len(some))
            row = order[source].pop()
            pcms.append(roughen(noise, row["pcm"]))
            targets.append(row["target"])
        loss = model.loss(pcms, targets)
        if not torch.isfinite(loss):
            halted = [f"the loss is not a number at step {step}"]
            break
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        schedule.step()
        optimizer.zero_grad()
        losses.append(float(loss.detach()))
        over = spent() >= args.dollars
        if step % 20 == 0 or step == 1:
            print(f"step {step}  loss {np.mean(losses[-20:]):.3f}  {(time.time() - began) / step:.2f} s a step  ${spent():.2f}", flush=True)
        if step % args.every and step != args.steps and not over:
            continue

        texts = score_all(model, records, args.batch)
        keep(step, texts)
        clips = gate.measure(records, texts)
        show(f"step {step}", clips)
        reasons, now = gate.reasons_to_stop(base, clips), gate.summary(clips)
        log.write(json.dumps({"step": step, "loss": np.mean(losses[-args.every:]), "dollars": spent(), "stopped_for": reasons, **now}) + "\n")
        log.flush()
        if reasons:
            halted = reasons
            break
        if best is None or now["all"]["wer"] < best[0]:
            best = (now["all"]["wer"], step)
            torch.save({"step": step, "scale": model.scale, "lora": model.state()}, args.out / "lora.pt")
            print("saved", ggml_file.write(args.template, model.merged(), args.out / "ggml-tuned-q8_0.bin"), flush=True)
        saved()
        if over:
            print(f"stopped at the budget of ${args.dollars}", flush=True)
            break
    if halted:
        (args.out / "HALTED.json").write_text(json.dumps({"step": step, "reasons": halted, "best_passing_step": best and best[1]}, indent=1))
        print("HALTED BY THE GATE:\n  " + "\n  ".join(halted), flush=True)
    log.close()
    saved()
    return {"halted": halted, "best": best, "start_wer": gate.summary(base)["all"]["wer"]}


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("model", "template", "data", "out"):
        parser.add_argument(f"--{name}", type=pathlib.Path, required=True)
    parser.add_argument("--steps", type=int, default=900)
    parser.add_argument("--every", type=int, default=150, help="steps between checkpoints")
    parser.add_argument("--batch", type=int, default=16)
    parser.add_argument("--rank", type=int, default=16)
    parser.add_argument("--lr", type=float, default=1e-4)
    parser.add_argument("--warmup", type=int, default=50)
    parser.add_argument("--validate", type=int, default=240, help="validation clips from each source")
    parser.add_argument("--dollars", type=float, default=math.inf, help="stop when this much is spent")
    parser.add_argument("--plant", action="store_true", help="a test: train it to add a word")
    return parser.parse_args(argv)


if __name__ == "__main__":
    result = train(arguments())
    print(json.dumps(result))
    sys.exit(3 if result["halted"] else 0)
