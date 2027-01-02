"""Does making quiet speech louder before the engine hears it make fewer words wrong?

    quiet.py run    FOLDER MODEL OUT.jsonl [--real]     transcribe every case
    quiet.py report OUT.jsonl                           errors per case, as Markdown
    quiet.py pauses FOLDER                              where Live Stream Mode would end a phrase

FOLDER holds the downloads named in README.md ("Quiet and whispered speech"). Nothing in
it may be committed. `--real` is for large-v3-turbo, which encodes only the real sound.

Every clip is set to a chosen loudness and mixed with a real room at a fixed one, then stored
in 16 bits like a recording. Each case is heard three times:

  off       as it is
  gain      everything louder by the same amount, at most 20 dB
  compress  quiet moments louder than loud ones (soft knee, at most 20 dB), but not the room

Levels are in dB below the loudest possible sound, as in SilenceTracker.swift.
"""
import argparse
import csv
import io
import json
import os
import pathlib
import time

import numpy as np
import torch

import scoring
import whisper_ref as ref

SLICE = ref.RATE // 50
TARGET, MOST_GAIN, CEILING = -25.0, 20.0, -1.0
THREADS = int(os.environ.get("LAB_THREADS", 6))
CLIPS = 24
HEARD = 16  # of each kind, evenly spread over those
ARMS = ["off", "gain", "compress"]
# (speech, room) per kind of speech. None is the recording as it came. large-v3-turbo moves every
# recording to one level by itself, so equal gain is only tried where it says "gain".
CASES = {"voiced": {(-25, -60): "off compress", (-50, -60): "off gain compress", (-55, -60): "off compress",
                    (-65, -75): "off gain compress"},
         "whisper phone": {None: "off gain compress", (-55, -60): "off compress"},
         "whisper studio": {(-55, -60): "off compress"}}
MODEL = LEARNED = None


def levels(sound):
    """The loudness of every 20 ms."""
    slices = sound[:len(sound) // SLICE * SLICE].reshape(-1, SLICE)
    return 10 * np.log10(slices.var(1) + 1e-12)


def speech_level(sound):
    """The average power of the slices that hold speech: those near the loudest."""
    found = levels(sound)
    loud = found[found > np.percentile(found, 95) - 20]
    return 10 * np.log10(np.mean(10 ** (loud / 10)))


def louder(sound, arm):
    """What the app would do before it hands the recording to the engine."""
    if arm == "off":
        return sound
    found = levels(sound)
    floor = np.percentile(found, 10)
    if arm == "gain":
        gain = np.full(len(sound), np.clip(TARGET - speech_level(sound), 0, MOST_GAIN))
    else:
        smooth = np.convolve(np.pad(found, 2, mode="edge"), np.ones(5) / 5, "valid")
        wanted = np.clip((TARGET - smooth) * 0.7, 0, MOST_GAIN)
        # The room stays down: the gain fades in from 3 to 9 dB above it.
        wanted *= np.clip((smooth - floor - 3) / 6, 0, 1)
        wanted = np.convolve(np.pad(wanted, 2, mode="edge"), np.ones(5) / 5, "valid")
        gain = np.interp(np.arange(len(sound)), np.arange(len(wanted)) * SLICE + SLICE / 2, wanted)
    sound = sound * 10 ** (gain / 20)
    # A limiter that looks 5 ms ahead, so that nothing is clipped.
    half = ref.RATE // 200
    peaks = np.lib.stride_tricks.sliding_window_view(np.pad(np.abs(sound), half), 2 * half + 1).max(1)
    return sound * np.minimum(1, 10 ** (CEILING / 20) / np.maximum(peaks, 1e-9))


def stored(sound):
    return np.clip(np.round(sound * 32768), -32768, 32767).astype("<i2")


def mix(sound, case, room):
    if case is None:
        return sound
    speech, floor = case
    room = room[:len(sound)]
    return sound * 10 ** ((speech - speech_level(sound)) / 20) + room * 10 ** ((floor - 10 * np.log10(room.var())) / 20)


def read(source):
    import soundfile
    from scipy.signal import resample_poly
    sound, rate = soundfile.read(source, always_2d=True)
    return resample_poly(sound.mean(1), ref.RATE, rate)


def spread(items, count=CLIPS):
    return items[::max(1, len(items) // count)][:count]


def sources(folder):
    """[(kind, name, sound, what was said)], chosen before anything was transcribed."""
    import pyarrow.parquet
    lab = folder / "lab"
    seen = {}
    for clip in json.loads((lab / "accuracy.json").read_text())["clips"]:
        if clip["split"] == "held-out" and 3 <= clip["duration_seconds"] < 7:
            seen.setdefault(clip["speaker"], clip)
    for clip in spread(list(seen.values())):
        yield "voiced", clip["id"], ref.read_wav(lab / f"clean/{clip['id']}.wav") / 32768, clip["transcript"]
    rows = []
    for file in sorted((folder / "hebrish").glob("*.parquet")):
        rows += pyarrow.parquet.read_table(file, columns=["audio", "id", "text", "duration_s"]).to_pylist()
    for row in spread([row for row in rows if 2.5 <= row["duration_s"] < 8]):
        yield "whisper phone", row["id"], read(io.BytesIO(row["audio"]["bytes"])), row["text"]
    for row in csv.DictReader((folder / "paired/chosen.csv").open()):
        yield "whisper studio", pathlib.Path(row["audio"]).stem, read(folder / "paired" / row["audio"]), row["text"]


def cases(folder):
    rooms = {name: read(folder / f"demand/{name}/ch01.wav") for name in ("OOFFICE", "DLIVING")}
    for number, (kind, name, sound, said) in enumerate(sources(folder)):
        if number % CLIPS * HEARD % CLIPS >= HEARD:
            continue
        room = list(rooms.values())[number % 2][number * 16000:]
        for case in CASES[kind]:
            heard = mix(sound, case, room)
            for arm in CASES[kind][case].split():
                yield {"kind": kind, "case": case, "arm": arm, "id": name, "said": said}, stored(louder(heard, arm))
    # Nobody speaks. Gain is forced here, which is worse than what the app would do.
    for number in range(HEARD):
        room = list(rooms.values())[number % 2][(100 + 7 * number) * 16000:][:3 * 16000]
        room = room * 10 ** ((-60 - 10 * np.log10(room.var())) / 20)
        for arm in ARMS:
            yield {"kind": "nobody", "case": (None, -60), "arm": arm, "id": str(number), "said": ""}, stored(louder(room, arm))


def hear(job):
    about, pcm = job
    options = ref.Options(real=LEARNED is not None)
    mel, _ = MODEL.mel(pcm, level=options.real)
    seek, text = 0, b""
    while seek < len(mel):
        part = mel[seek:seek + ref.FULL_FRAMES]
        ctx = options.context(len(part))
        sound = MODEL.encode_real(part, ctx, LEARNED) if options.real else MODEL.encode(part, 0.0, ctx)
        found, = ref.decode(MODEL, [sound], options, [options.last_start(len(part), MODEL.pieces)])
        pieces, move = ref.apply_window(found.tokens, found.logprob, found.no_speech, len(part), MODEL.pieces.ts_begin)
        text += b" ".join(MODEL.text(piece) for piece in pieces)
        seek += move
    return {**about, "text": text.decode("utf-8", "replace").strip()}


def key(about):
    return about["kind"], str(tuple(about["case"]) if about["case"] else None), about["arm"], about["id"]


def run(args):
    global MODEL, LEARNED
    torch.set_grad_enabled(False)
    done = {key(json.loads(line)) for line in args.out.read_text().splitlines()} if args.out.exists() else set()
    jobs = [job for job in cases(args.folder) if key(job[0]) not in done]
    # In a random order, so that a run that was stopped early is still a fair sample.
    np.random.default_rng(1).shuffle(jobs)
    MODEL = ref.Model(args.model)
    torch.set_num_threads(THREADS)
    if args.real:
        LEARNED = MODEL.learn_silence()
    began = time.time()
    # One process, because every copy of large-v3-turbo takes gigabytes.
    with args.out.open("a") as out:
        for result in map(hear, jobs):
            out.write(json.dumps(result) + "\n")
            out.flush()
    print(f"{len(jobs)} recordings in {time.time() - began:.0f} s")


def report(args):
    table = {}
    for row in map(json.loads, args.out.read_text().splitlines()):
        said, heard = scoring.words(row["said"]), scoring.words(row["text"])
        case = tuple(row["case"]) if row["case"] else None
        table.setdefault((row["kind"], case), {}).setdefault(row["arm"], {})[row["id"]] = (
            scoring.distance(said, heard), len(said), row["text"])
    print("| Speech | Level, room | Louder by | Clips | Words | Errors before | Errors after | Better / worse | Same text |")
    print("|---|---|---|---:|---:|---:|---:|---:|---:|")
    for (kind, case), arms in sorted(table.items(), key=str):
        for arm in ARMS[1:]:
            both = [(arms["off"][clip], arms[arm][clip]) for clip in arms.get(arm, {}) if clip in arms["off"]]
            if not both:
                continue
            words = sum(before[1] for before, _ in both)
            before, after = (sum(pair[side][0] for pair in both) for side in (0, 1))
            share = (lambda errors: f"{errors} ({100 * errors / words:.1f}%)") if words else str
            better, worse = sum(b[0] > a[0] for b, a in both), sum(b[0] < a[0] for b, a in both)
            same = sum(b[2] == a[2] for b, a in both)
            print(f"| {kind} | {case or 'as recorded'} | {arm} | {len(both)} | {words} | {share(before)} | {share(after)} "
                  f"| {better} / {worse} | {same} |")


def follow(pcm):
    """For every 20 ms: is it speech (plain loudness), and does speech go on (soft sounds too)?

    A port of SilenceTracker.swift, so change both together.
    """
    sound = pcm / 32768
    plain, sharp = levels(sound), levels(sound - 0.9 * np.r_[0, sound[:-1]])
    background = soft_background = -40.0
    last, powers, speech, going_on = None, [], [], []
    for now, (level, sharp_level) in enumerate(zip(plain, sharp)):
        background = min(max(min(level, background + 0.04), -70), -40)
        powers = [*powers[-4:], 10 ** (sharp_level / 10)]
        smoothed = 10 * np.log10(np.mean(powers))
        soft_background = min(max(min(smoothed, soft_background + 0.04), -85), -40)
        is_speech = level > background + 9
        is_soft = last is not None and now - last <= 15 and min(sharp_level, smoothed) > soft_background + 5
        if is_speech or is_soft:
            last = now
        speech.append(is_speech)
        going_on.append(is_speech or is_soft)
    return speech, going_on


def phrase_ends(speech, going_on):
    """Where a phrase ends: after 0.3 s of speech and a pause of 0.7 s (PhrasePolicy.swift)."""
    ends, loud, last = [], 0, None
    for now, (is_speech, goes_on) in enumerate(zip(speech, going_on)):
        loud += is_speech
        if goes_on:
            last = now
        elif last is not None and loud >= 15 and now - last >= 35:
            ends.append(now)
            loud = 0
    return ends


def pauses(args):
    rooms = [read(args.folder / f"demand/{name}/ch01.wav") for name in ("OOFFICE", "DLIVING")]
    groups = {-25: "normal", -50: "quiet", -55: "quiet", -65: "faint microphone"}
    count = {name: [0, 0, 0] for name in groups.values()}
    for number, (_, _, sound, _) in enumerate(sources(args.folder)):
        # Half a second of room before, two seconds after.
        alone = np.r_[np.zeros(ref.RATE // 2), sound, np.zeros(2 * ref.RATE)]
        heard = levels(alone)
        over = np.flatnonzero(heard > max(speech_level(sound) - 25, np.percentile(levels(sound), 5) + 6))[-1]
        room = rooms[number % 2][number * ref.RATE:][:len(alone)]
        for level, name in groups.items():
            floor = -75 if level == -65 else -60
            mixed = alone * 10 ** ((level - speech_level(sound)) / 20) + room * 10 ** ((floor - 10 * np.log10(room.var())) / 20)
            speech, going_on = follow(stored(mixed))
            row = count[name]
            row[0] += 1
            row[1] += any(end < over for end in phrase_ends(speech, speech))
            row[2] += any(end < over for end in phrase_ends(speech, going_on))
    print("| | Clips | Cut before the end, plain loudness | With soft sounds |\n|---|---:|---:|---:|")
    for name, row in count.items():
        print(f"| {name} | {row[0]} | {row[1]} | {row[2]} |")
    found = [0, 0]
    for room in rooms:
        for start in range(8):
            part = room[start * 30 * ref.RATE:][:30 * ref.RATE]
            speech, going_on = follow(stored(part * 10 ** ((-60 - 10 * np.log10(part.var())) / 20)))
            found = [found[0] + len(phrase_ends(speech, speech)), found[1] + len(phrase_ends(speech, going_on))]
    print(f"| nobody speaks, 8 minutes: phrases | | {found[0]} | {found[1]} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(required=True)
    one = commands.add_parser("run")
    one.add_argument("folder", type=pathlib.Path)
    one.add_argument("model", type=pathlib.Path)
    one.add_argument("out", type=pathlib.Path)
    one.add_argument("--real", action="store_true")
    one.set_defaults(do=run)
    two = commands.add_parser("report")
    two.add_argument("out", type=pathlib.Path)
    two.set_defaults(do=report)
    three = commands.add_parser("pauses")
    three.add_argument("folder", type=pathlib.Path)
    three.set_defaults(do=pauses)
    args = parser.parse_args()
    args.do(args)


if __name__ == "__main__":
    main()
