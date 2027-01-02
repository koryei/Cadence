"""Transcribes the accuracy clips with one idea switched on, and saves every result.

    lab.py run NAME --split tune [--sets clean,noise10] [options]

Options are the fields of `Options` in whisper_ref.py, such as --margin 2 --beams 3.
Results go to LAB_DIR/raw/NAME.SPLIT.jsonl, one line per clip. Clips that are already
in the file are skipped, so a run can be stopped and started again.
"""
import argparse
import dataclasses
import json
import os
import pathlib
import time

import torch

import whisper_ref as ref

# The clips, the model and every result live here. LAB_DIR moves it elsewhere,
# which is handy when several checkouts share one copy of the speech.
LAB = pathlib.Path(
    os.environ.get("LAB_DIR") or pathlib.Path(__file__).resolve().parents[2] / "vendor/accuracy-lab")
SETS = ["clean", "noise10", "noise5", "quiet12", "quiet20"]
WORKERS = 6
# Decoding rows together saves time. This caps the memory it takes, in encoder positions.
MOST_POSITIONS = 12000
MODEL = OPTIONS = CACHE = TAIL = ENGLISH = LEARNED = None


def clips(sets, split):
    """[(set, clip)], with `split` one of tune, held-out, all."""
    accuracy = json.loads((LAB / "clips/accuracy.json").read_text())["clips"]
    chosen = []
    for name in sets:
        listed = LAB / f"clips/{name}.json"
        source = json.loads(listed.read_text())["clips"] if listed.exists() else accuracy
        chosen += [(name, clip) for clip in source if split == "all" or clip.get("split", split) == split]
    return chosen


def encoded(kind, clip, first, piece, silence, ctx):
    """The encoder's result, kept on disk for today's settings because many ideas share it."""
    if OPTIONS.real:
        return MODEL.encode_real(piece, ctx, LEARNED)
    if ctx < ref.FULL_CTX or CACHE is None:
        return MODEL.encode(piece, silence if OPTIONS.fill == "silence" else 0.0, ctx)
    path = CACHE / f"{kind}.{clip['id']}.{first}.pt"
    if path.exists():
        return torch.load(path).float()
    result = MODEL.encode(piece, 0.0, ctx)
    torch.save(result.half(), path)
    return result.half().float()


def rare_words(transcript):
    """The clip's own names and rare words, in the order said.

    This is the answer key, used only to find out what a perfect personal
    dictionary could do. It is not a setting anyone could ship.
    """
    if ENGLISH is None:
        return ""
    words = []
    for word in transcript.split():
        word = word.lower().strip(".,;:!?'\"")
        if word and word not in ENGLISH and word not in words:
            words.append(word)
    return ", ".join(words[:20])


def word_mask(model, words):
    """The word pieces that some English word is spelled with, and the end token.

    Each word is allowed as it would start and in the middle of a sentence, and
    the pieces an apostrophe needs are allowed too, so that "don't" and "Albert's"
    stay possible. A restriction like this cannot invent a correct word: it can
    only stop the engine from writing something no dictionary has.
    """
    allowed = torch.zeros(model.pieces.size, dtype=torch.bool)
    for word in words:
        allowed[model.encode_text(" " + word)] = True
        allowed[model.encode_text(" " + word.capitalize())] = True
    for form in ("'s", "'t", "'re", "'ve", "'m", "'ll", "'d"):
        allowed[model.encode_text(form)] = True
    allowed[model.pieces.eot] = True
    return allowed


def options_for(clip):
    return dataclasses.replace(OPTIONS, prompt=rare_words(clip["transcript"])) if OPTIONS.prompt_truth else OPTIONS


def transcribe(items):
    """A few clips together, each moving through its own windows like the engine does."""
    states = []
    for kind, clip in items:
        mel, silence = MODEL.mel(ref.read_wav(LAB / f"clips/{kind}/{clip['id']}.wav"), OPTIONS.real)
        states.append({"kind": kind, "clip": clip, "mel": mel, "silence": silence, "seek": 0, "pieces": [], "windows": []})
    while live := [s for s in states if s["seek"] < len(s["mel"])]:
        waiting = []
        # Too little sound left for a sentence to start in it.
        for s in live:
            if OPTIONS.stop is not None and s["seek"] and len(s["mel"]) - s["seek"] <= OPTIONS.stop * 100:
                s["seek"] = len(s["mel"])
        for s in [s for s in live if s["seek"] < len(s["mel"])]:
            piece = s["mel"][s["seek"]:s["seek"] + ref.FULL_FRAMES]
            ctx = OPTIONS.context(len(piece))
            sound = encoded(s["kind"], s["clip"], s["seek"], piece, s["silence"], ctx)
            if OPTIONS.tail:
                sound = torch.cat([sound, TAIL[len(sound):]])
            waiting.append((s, len(piece), sound, ctx))
        waiting.sort(key=lambda w: len(w[2]))
        while waiting:
            batch = [waiting.pop()]
            limit = 1 if OPTIONS.prompt_truth else MOST_POSITIONS
            while waiting and (len(batch) + 1) * len(batch[0][2]) <= limit:
                batch.append(waiting.pop())
            options = options_for(batch[0][0]["clip"])
            results = ref.decode(MODEL, [b[2] for b in batch], options, [OPTIONS.last_start(b[1], MODEL.pieces) for b in batch])
            for (s, frames, sound, ctx), r in zip(batch, results):
                first_steps = 0
                if OPTIONS.guard and ctx < ref.FULL_CTX and ref.suspicious(r):
                    first_steps = r.steps
                    piece = s["mel"][s["seek"]:s["seek"] + frames]
                    sound = encoded(s["kind"], s["clip"], s["seek"], piece, s["silence"], ref.FULL_CTX)
                    r, = ref.decode(MODEL, [sound], OPTIONS, [OPTIONS.last_start(frames, MODEL.pieces)])
                pieces, move = ref.apply_window(r.tokens, r.logprob, r.no_speech, frames, MODEL.pieces.ts_begin)
                s["windows"].append({"first": s["seek"], "frames": frames, "ctx": ctx, "again": bool(first_steps), "tokens": r.tokens,
                                     "logprob": round(r.logprob, 4), "least": round(r.least, 3),
                                     "no_speech": round(r.no_speech, 4), "ratio": round(r.ratio, 3),
                                     "steps": r.steps + first_steps, "temperature": r.temperature})
                s["pieces"] += pieces
                s["seek"] += move
    lines = [(s, [MODEL.text(p).strip().decode("utf-8", "replace") for p in s["pieces"]]) for s in states]
    return [{"set": s["kind"], "id": s["clip"]["id"], "text": "\n".join(t for t in texts if t), "windows": s["windows"]}
            for s, texts in lines]


def prepare(args):
    global MODEL, OPTIONS, CACHE, TAIL, ENGLISH, LEARNED
    torch.set_num_threads(1)
    torch.set_grad_enabled(False)
    MODEL = ref.Model(args.model)
    if args.weights:
        import quantise
        quantise.apply(MODEL, args.weights)
    names = [f.name for f in dataclasses.fields(ref.Options)]
    OPTIONS = ref.Options(**{n: v for n in names if (v := getattr(args, n)) is not None})
    if not args.weights and args.model == LAB / "models/ggml-base.en.bin" and OPTIONS.fill == "zero":
        CACHE = LAB / "encoded"
        CACHE.mkdir(exist_ok=True)

    if args.english:
        ENGLISH = set(args.english.read_text().lower().split())

    if OPTIONS.only_words:
        if not ENGLISH:
            raise SystemExit("--only-words needs --english, a list of the words that may be said")
        began = time.time()
        MODEL.word_mask = word_mask(MODEL, sorted(ENGLISH))
        print(f"allowed pieces: {int(MODEL.word_mask.sum())} in {time.time() - began:.0f} s", flush=True)

    if OPTIONS.tail:
        TAIL = MODEL.encode(torch.zeros(0, len(MODEL.filters)), 0.0, ref.FULL_CTX)
    if OPTIONS.real:
        torch.set_num_threads(WORKERS)
        LEARNED = MODEL.learn_silence()
        torch.set_num_threads(1)


def run(args):
    out = LAB / f"raw/{args.name}.{args.split}.jsonl"
    out.parent.mkdir(exist_ok=True)
    done = {(r["set"], r["id"]) for r in map(json.loads, out.read_text().splitlines())} if out.exists() else set()
    todo = [c for c in clips(args.sets.split(","), args.split) if (c[0], c[1]["id"]) not in done]
    todo.sort(key=lambda c: -c[1]["duration_seconds"])
    if args.limit:
        todo = todo[::max(1, len(todo) // args.limit)]
    jobs = [todo[i:i + 16] for i in range(0, len(todo), 16)]
    prepare(args)
    began = time.time()
    # Forked workers share the weights, so six of them fit in the memory limit.
    with torch.multiprocessing.get_context("fork").Pool(WORKERS) as pool, out.open("a") as f:
        for results in pool.imap_unordered(transcribe, jobs):
            f.writelines(json.dumps(r) + "\n" for r in results)
            f.flush()
    print(f"{args.name}.{args.split}: {len(todo)} clips in {time.time() - began:.0f} s", flush=True)


def converter(field):
    """How one option is read: a whole number, a word, or a number that may be left out."""
    if field.type is int:
        return int
    return str if field.type is str else float


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["run"])
    parser.add_argument("name")
    parser.add_argument("--split", choices=["tune", "held-out", "all"], required=True)
    parser.add_argument("--sets", default=",".join(SETS))
    parser.add_argument("--limit", type=int, help="only about this many clips, evenly spread over the lengths")
    parser.add_argument("--model", type=pathlib.Path, default=LAB / "models/ggml-base.en.bin")
    parser.add_argument("--weights", help="a recipe from quantise.py, such as q8_0")
    parser.add_argument("--english", type=pathlib.Path, help="ordinary English words, one per line")
    for field in dataclasses.fields(ref.Options):
        if field.type is bool:
            parser.add_argument(f"--{field.name.replace('_', '-')}", dest=field.name, action="store_true", default=None)
        else:
            parser.add_argument(f"--{field.name.replace('_', '-')}", dest=field.name, type=converter(field))
    run(parser.parse_args())


if __name__ == "__main__":
    main()
