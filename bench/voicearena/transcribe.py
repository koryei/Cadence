"""Transcribes the Voice Arena clips, one line of text each, and records what did it.

    transcribe.py --manifest vendor/voicearena/manifest.json --out vendor/voicearena/raw/base.en

**What this runs, and what it does not.** Cadence's shipped engine is
`whisper.blood`: Blood 0.0.22 and Metal shaders, linked against Apple's Metal and
Foundation frameworks. It cannot be built or run on Linux, so this benchmark
cannot run it here (see README.md for the exact errors). What it runs instead is
`bench/accuracy-lab/whisper_ref.py`, the accuracy lab's port of the engine's own
rules onto the CPU, reading the same `ggml-base.en.bin` weights the app reads:
the same sound preparation, the same choice of each word piece, the same way a
long recording moves from window to window. The numbers it produces describe that
port. They are not the app's numbers, and are never called the engine's.

Every run writes a `.meta.json` beside its results saying exactly this, with the
versions and checksums it saw.
"""
import argparse
import dataclasses
import hashlib
import json
import os
import pathlib
import platform
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
LAB = ROOT / "bench/accuracy-lab"
sys.path.insert(0, str(LAB))

WORKERS = 6
# The same weights the app reads, whose checksum engine/setup fetches.
BASE_EN_SHA256 = "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002"


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def blob_hash(path):
    """The hash git would give a file, so a result names the exact code that made it."""
    data = path.read_bytes()
    return hashlib.sha1(b"blob %d\x00" % len(data) + data).hexdigest()


def transcribe(job):
    """One clip through the engine's rules: prepare the sound, then move window by window.

    This is `transcribe()` in `lab.py`, cut down to a single clip. The windows, the
    rules that choose each word piece and the way the text is put back together are
    that file's, unchanged.
    """
    global MODEL, OPTIONS
    path, clip_id = job
    began = time.time()
    mel, silence = MODEL.mel(ref.read_wav(path))
    seek, pieces, windows = 0, [], []
    while seek < len(mel):
        piece = mel[seek:seek + ref.FULL_FRAMES]
        context = OPTIONS.context(len(piece))
        sound = MODEL.encode(piece, silence if OPTIONS.fill == "silence" else 0.0, context)
        result = ref.decode(MODEL, [sound], OPTIONS, [OPTIONS.last_start(len(piece), MODEL.pieces)])[0]
        found, move = ref.apply_window(result.tokens, result.logprob, result.no_speech, len(piece),
                                       MODEL.pieces.ts_begin)
        pieces += found
        windows.append({"first": seek, "frames": len(piece), "context": context,
                        "no_speech": round(result.no_speech, 3), "steps": result.steps})
        seek += move
    texts = [MODEL.text(piece).strip().decode("utf-8", "replace") for piece in pieces]
    return {"id": clip_id, "text": "\n".join(text for text in texts if text),
            "seconds": round(time.time() - began, 2), "windows": windows}


def prepare(model_path, options):
    """Loads the weights once, in the parent, so that forked workers share them."""
    global MODEL, OPTIONS, ref
    import torch
    import whisper_ref
    ref = whisper_ref
    torch.set_num_threads(1)
    torch.set_grad_enabled(False)
    MODEL = ref.Model(model_path)
    OPTIONS = options
    return torch


def meta(args, torch, options, started, count):
    """Everything a reader needs to judge the numbers, recorded rather than remembered."""
    return {
        "run": args.name,
        "what_ran": {
            "kind": "bench/accuracy-lab/whisper_ref.py, the accuracy lab's CPU port of whisper.blood's rules",
            "is_the_shipped_engine": False,
            "reason": ("whisper.blood is Blood 0.0.22 plus Metal shaders linked against Apple's Metal and "
                       "Foundation frameworks. It does not build or run on Linux, so the app's own binary "
                       "cannot produce this number here. See bench/voicearena/README.md for the errors."),
            "source_sha1": blob_hash(LAB / "whisper_ref.py"),
            "source_path": "bench/accuracy-lab/whisper_ref.py",
            "lab_script": "bench/accuracy-lab/lab.py (the same window loop, one clip at a time)",
        },
        "model": {"file": str(args.model), "sha256": sha256(args.model),
                  "is_the_apps_base_en": sha256(args.model) == BASE_EN_SHA256},
        "options": dataclasses.asdict(options),
        "machine": {"platform": platform.platform(), "machine": platform.machine(),
                    "processors": os.cpu_count(), "acceleration": "CPU only: no Metal, no CUDA",
                    "workers": args.workers},
        "versions": {"python": platform.python_version(), "torch": torch.__version__},
        "clips": count,
        "git_commit": git_commit(),
        "started": started,
        "finished": None,
    }


def git_commit():
    try:
        import subprocess
        return subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"], check=True,
                              capture_output=True, text=True).stdout.strip()
    except Exception:
        return "unknown"


def parse_options():
    """The lab's defaults, as they are. Nothing here is tuned on this set."""
    import whisper_ref
    return whisper_ref.Options()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", type=pathlib.Path, default=ROOT / "vendor/voicearena/manifest.json")
    parser.add_argument("--out", type=pathlib.Path, default=ROOT / "vendor/voicearena/raw")
    parser.add_argument("--model", type=pathlib.Path, default=ROOT / "models/ggml-base.en.bin")
    parser.add_argument("--name", default="base.en")
    parser.add_argument("--workers", type=int, default=WORKERS)
    parser.add_argument("--limit", type=int, help="only the first few clips, for a check")
    parser.add_argument("--clips", type=pathlib.Path, default=ROOT / "vendor/voicearena/clips")
    args = parser.parse_args()

    if not args.model.exists():
        sys.exit(f"{args.model} is missing: bench/accuracy-lab/setup.sh fetches the model")
    if not args.manifest.exists():
        sys.exit(f"{args.manifest} is missing: run bench/voicearena/extract.py first")
    clips = json.loads(args.manifest.read_text())["clips"]
    if args.limit:
        clips = clips[:args.limit]

    started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    options = parse_options()
    torch = prepare(args.model, options)

    args.out.mkdir(parents=True, exist_ok=True)
    results = args.out / f"{args.name}.jsonl"
    details = args.out / f"{args.name}.meta.json"
    fresh = not results.exists()
    done = {json.loads(line)["id"] for line in results.read_text().splitlines()} if not fresh else set()
    todo = [c["id"] for c in clips if c["id"] not in done]
    print(f"{args.name}: {len(todo)} of {len(clips)} clips to do "
          f"({len(done)} already here), {args.workers} workers, CPU only", flush=True)

    began = time.time()
    with torch.multiprocessing.get_context("fork").Pool(args.workers) as pool, results.open("a") as out:
        jobs = [(args.clips / f"{clip_id}.wav", clip_id) for clip_id in todo]
        for record in pool.imap_unordered(transcribe, jobs, chunksize=1):
            out.write(json.dumps(record) + "\n")
            out.flush()
            print(f"  {record['id']}: {record['seconds']:5.1f} s, "
                  f"{len(record['text'].split())} words", flush=True)
    spent = time.time() - began

    # A run that was stopped and started again must not rewrite the record of the
    # work already done: the first start and the total time are what happened.
    kept = json.loads(details.read_text()) if details.exists() and not fresh else {}
    if not todo and kept:
        print(f"\nnothing to do; {results} and its record are unchanged")
        return
    written = meta(args, torch, options, kept.get("started", started), len(clips))
    written["finished"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    written["wall_seconds"] = round(kept.get("wall_seconds", 0) + spent, 1)
    written["invocations"] = kept.get("invocations", 0) + 1
    details.write_text(json.dumps(written, indent=2) + "\n")
    print(f"\n{args.name}: {len(todo)} clips in {spent:.0f} s wall clock")
    print(f"results: {results}")
    print(f"what ran: {written['what_ran']['kind']} (not the shipped engine)")


if __name__ == "__main__":
    main()
