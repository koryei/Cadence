"""What does Live Stream Mode lose by transcribing one phrase at a time?

    phrases.py --clips DIR --manifest FILE --whole base.en.jsonl --out DIR

Cuts each Voice Arena clip where the app would (`SilenceTracker` and `PhrasePolicy`,
ported below), transcribes every phrase on its own with the accuracy lab's CPU port of
the engine, joins the texts and counts wrong words against the whole clip's transcript.
Like everything in this folder it describes that port, not the app on a Mac.
"""
import argparse
import json
import math
import pathlib
import sys
import time

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import scoring  # noqa: E402

SLICE = 320  # 20 ms, as in SilenceTracker.swift
RATE = 16_000

# name: [(phrase is shorter than this many seconds, pause that ends it)], tried in order.
# None as a pause means that such a short phrase is never cut.
POLICIES = {
    "any-0.3": [(math.inf, 0.3)],
    "1.5s-0.3": [(1.5, None), (math.inf, 0.3)],
    "1.5s-0.5": [(1.5, None), (math.inf, 0.5)],
    "1.5s-0.7": [(1.5, None), (math.inf, 0.7)],
    "app": [(math.inf, 0.7)],  # PhrasePolicy.swift, which also wants 0.3 s of speech
}


def cuts(pcm, policy):
    """[(first sample, last sample, loud samples)] of each phrase. The clip's end ends the last."""
    background, speech_end, start, loud, found = -40.0, None, 0, 0, []
    for index in range(len(pcm) // SLICE):
        piece = pcm[index * SLICE:(index + 1) * SLICE].astype(np.float64)
        power = piece.var()
        now = (index + 1) * SLICE
        if power > 0:
            level = 10 * math.log10(power / 32768 ** 2)
            background = min(max(min(level, background + 0.04), -70.0), -40.0)
            if level > background + 9:
                speech_end = now
                loud += SLICE
        if speech_end is None or speech_end <= start:
            continue
        pause = next(p for limit, p in policy if (now - start) / RATE < limit)
        if policy is POLICIES["app"] and loud < 0.3 * RATE:
            continue
        if pause is not None and now - speech_end >= pause * RATE:
            found.append((start, now, loud))
            start, loud = now, 0
    return found + [(start, len(pcm), loud)]


def is_noise(text, no_speech, samples, loud):
    """PhrasePolicy.judge: what the app does not type."""
    count = sum(any(c.isalnum() for c in word) for word in text.split())
    if not count:
        return True
    return loud < 0.3 * RATE and (no_speech >= 0.6 or count > 2 + 8 * samples / RATE)


def transcribe(job):
    import whisper_ref as ref
    path, first, last = job
    pcm = ref.read_wav(path)[first:last]
    mel, _ = MODEL.mel(pcm)
    seek, pieces, doubt = 0, [], 0.0
    while seek < len(mel):
        piece = mel[seek:seek + ref.FULL_FRAMES]
        sound = MODEL.encode(piece, 0.0, OPTIONS.context(len(piece)))
        result = ref.decode(MODEL, [sound], OPTIONS, [OPTIONS.last_start(len(piece))])[0]
        found, move = ref.apply_window(result.tokens, result.logprob, result.no_speech, len(piece))
        pieces += found
        doubt = max(doubt, result.no_speech)
        seek += move
    texts = [MODEL.text(p).strip().decode("utf-8", "replace") for p in pieces]
    return [path.stem, first, last, " ".join(t for t in texts if t), round(doubt, 3)]


def main():
    global MODEL, OPTIONS
    import torch
    import wave
    import whisper_ref as ref
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--clips", type=pathlib.Path, required=True)
    parser.add_argument("--manifest", type=pathlib.Path, required=True)
    parser.add_argument("--whole", type=pathlib.Path, required=True)
    parser.add_argument("--model", type=pathlib.Path, required=True)
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--every", type=int, default=1, help="only every so many clips")
    parser.add_argument("--policies", nargs="*", default=list(POLICIES))
    parser.add_argument("--show-dropped", action="store_true")
    args = parser.parse_args()
    clips = {c["id"]: c for c in json.loads(args.manifest.read_text())["clips"]}
    whole = {r["id"]: r["text"] for r in map(json.loads, args.whole.read_text().splitlines())}
    clips = {i: clips[i] for i in sorted(clips.keys() & whole.keys())[::args.every]}
    plan, sounds = {}, {}
    for clip in clips:
        with wave.open(str(args.clips / f"{clip}.wav")) as f:
            assert f.getframerate() == RATE and f.getnchannels() == 1, clip
            sounds[clip] = np.frombuffer(f.readframes(f.getnframes()), np.int16)
        for name in args.policies:
            plan[name, clip] = cuts(sounds[clip], POLICIES[name])

    args.out.mkdir(parents=True, exist_ok=True)
    cache = args.out / "phrases.jsonl"
    done = {}
    if cache.exists():
        done = {tuple(r[:3]): r for r in map(json.loads, cache.read_text().splitlines())}
    todo = sorted({(c, a, b) for (_, c), spans in plan.items() for a, b, _ in spans} - done.keys())
    print(f"{len(todo)} phrases to transcribe", flush=True)
    torch.set_num_threads(1)
    torch.set_grad_enabled(False)
    MODEL, OPTIONS = ref.Model(args.model), ref.Options()
    began = time.time()
    with torch.multiprocessing.get_context("fork").Pool(args.workers) as pool, cache.open("a") as out:
        for r in pool.imap_unordered(transcribe, [(args.clips / f"{c}.wav", a, b) for c, a, b in todo]):
            out.write(json.dumps(r) + "\n")
            out.flush()
            done[tuple(r[:3])] = r
    print(f"{time.time() - began:.0f} s")

    # `spoken` is what was said, before anyone tidied it.
    truth = {i: scoring.words(c["spoken"]) for i, c in clips.items()}
    total = sum(map(len, truth.values()))
    base = sum(scoring.distance(truth[i], scoring.words(whole[i])) for i in clips)
    print(f"{len(clips)} clips, {total} words. Whole clip: {base} wrong, {100 * base / total:.2f}%")
    for name in args.policies:
        wrong, unfiltered, lengths, dropped = 0, 0, [], []
        for clip in clips:
            spans = plan[name, clip]
            heard = [(*done[clip, a, b][3:], b - a, loud) for a, b, loud in spans]
            kept = [h[0] for h in heard if not is_noise(*h)]
            dropped += [h for h in heard if h[0] and is_noise(*h)]
            wrong += scoring.distance(truth[clip], scoring.words(" ".join(kept)))
            unfiltered += scoring.distance(truth[clip], scoring.words(" ".join(h[0] for h in heard)))
            lengths += [(b - a) / RATE for a, b, _ in spans]
        print(f"{name:10} {wrong} wrong, {100 * wrong / total:.2f}%  phrases {len(lengths)}, "
              f"median {np.median(lengths):.1f} s, 95th percentile {np.percentile(lengths, 95):.1f} s; {unfiltered} wrong without the noise rule")
        if args.show_dropped:
            for text, doubt, samples, loud in dropped:
                print(f"    dropped ({doubt}, {samples / RATE:.1f} s, {loud / RATE:.2f} s loud): {text[:70]}")


if __name__ == "__main__":
    main()
