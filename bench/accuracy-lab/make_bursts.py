"""Cuts bursts out of LibriSpeech for the accuracy lab.

    make_bursts.py LIBRISPEECH ALIGNMENTS CLIPS

CLIPS holds accuracy.json and speed.json from bench/clips and gets two new sets:
  burst4   four words, 1.0 to 2.0 seconds, about 1.5
  burst2   two words, 0.4 to 1.0 seconds, to look for failures on very short sound

The rule, fixed before any burst was transcribed. Only speakers of the accuracy
clips, who keep their half, so no voice is in both halves. Never a recording used in
accuracy.json, speed.json or the 24 benchmark clips. A cut needs a pause of at least
40 ms on both sides and goes through its middle, at most 100 ms from the words. The
first and last 20 ms must be 15 dB quieter than the whole cut. Of the cuts that are
left, take the first ones per speaker in the order of the SHA256 of their name.
"""
import collections
import hashlib
import json
import pathlib
import re
import subprocess
import sys
import wave

import numpy as np

RATE, PAUSE, REACH, EDGE = 16000, 0.04, 0.1, 320
KINDS = {"burst4": (4, 1.0, 2.0, 7), "burst2": (2, 0.4, 1.0, 4)}  # words, seconds, clips per speaker


def intervals(path):
    text = path.read_text().split('name = "phones"')[0]
    return [(w.upper(), float(a), float(b))
            for a, b, w in re.findall(r'xmin = (\S+)\s+xmax = (\S+)\s+text = "(.*)"', text)]


def cuts(clip, timing, count, shortest, longest):
    for i in range(1, len(timing) - count):
        run, before, after = timing[i:i + count], timing[i - 1], timing[i + count]
        if any(not w for w, _, _ in run) or before[0] or after[0]:
            continue
        gaps = [b - a for _, a, b in (before, after)]
        start, end = run[0][1] - min(REACH, gaps[0] / 2), run[-1][2] + min(REACH, gaps[1] / 2)
        if min(gaps) >= PAUSE and shortest <= end - start <= longest:
            yield {"id": f"{clip}-w{round(start * RATE)}", "source": clip, "start": round(start * RATE),
                   "end": round(end * RATE), "transcript": " ".join(w for w, _, _ in run)}


def samples(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "s16le", "-"], capture_output=True, check=True)
    return np.frombuffer(raw.stdout, "<i2")


def quiet_edges(sound):
    level = lambda s: np.mean(s.astype(float) ** 2)
    return max(level(sound[:EDGE]), level(sound[-EDGE:])) <= level(sound) / 10 ** 1.5


def main():
    speech, alignments, out = map(pathlib.Path, sys.argv[1:])
    accuracy = json.loads((out / "accuracy.json").read_text())["clips"]
    used = {c["id"] for c in accuracy + json.loads((out / "bench24.json").read_text())["clips"]}
    used |= {c["source"] for c in json.loads((out / "speed.json").read_text())["clips"]}
    halves = {c["speaker"]: (c["part"], c["split"]) for c in accuracy}
    for kind, (count, shortest, longest, wanted) in KINDS.items():
        (out / kind).mkdir(exist_ok=True)
        chosen = []
        for speaker, (part, split) in halves.items():
            options = [c for path in (alignments / part / speaker).rglob("*.TextGrid") if path.stem not in used
                       for c in cuts(path.stem, intervals(path), count, shortest, longest)]
            options.sort(key=lambda c: hashlib.sha256(c["id"].encode()).hexdigest())
            taken = 0
            for cut in options:
                if taken == wanted:
                    break
                chapter = cut["source"].split("-")[1]
                sound = samples(speech / part / speaker / chapter / f"{cut['source']}.flac")[cut["start"]:cut["end"]]
                if not quiet_edges(sound):
                    continue
                taken += 1
                with wave.open(str(out / kind / f"{cut['id']}.wav"), "wb") as f:
                    f.setparams((1, 2, RATE, 0, "NONE", ""))
                    f.writeframes(sound.tobytes())
                chosen.append({**cut, "speaker": speaker, "split": split, "duration_seconds": len(sound) / RATE})
        (out / f"{kind}.json").write_text(json.dumps({"clips": chosen}, indent=0))
        print(kind, collections.Counter(c["split"] for c in chosen),
              "mean seconds", round(np.mean([c["duration_seconds"] for c in chosen]), 2))


if __name__ == "__main__":
    main()
