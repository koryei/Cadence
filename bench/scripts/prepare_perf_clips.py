"""Builds the clips for PerfBench: speed groups, accuracy set and derived sets.

    prepare_perf_clips.py build  LIBRISPEECH NOISE.wav MANIFESTS OUT
    prepare_perf_clips.py select LIBRISPEECH NOISE.wav MANIFESTS OUT ALIGNMENTS

LIBRISPEECH holds test-clean and test-other. MANIFESTS is bench/clips. "build"
recreates every clip and checks that it is identical to the original. "select"
picks the clips again; it is only needed to change a rule below, and it needs
the published word timings (https://zenodo.org/records/2619474, CC BY 4.0).

The rules, fixed before any clip was timed or transcribed:

Speed clips, all from test-clean, never one of the 24 clips in manifest.json:
  1. For 5, 15 and 20 seconds, take the 12 recordings closest to that length,
     each from a different speaker. Settle ties by name.
  2. For 1.5 seconds, look for four words in a row with a pause of at least
     100 ms before and after them. Cut in the middle of each pause, but at most
     100 ms away from the words. Keep cuts of 1.25 to 1.75 seconds.
  3. Check the cut by loudness as well, because word timings can be wrong: the
     first and last 30 ms must be at least 20 dB quieter than the whole cut.
     Take the 24 closest to 1.5 seconds, each from a different speaker.

Accuracy clips, from test-clean and test-other, never one used for speed:
  1. Consider recordings of 2 to 20 seconds that have word timings.
  2. Order speakers and recordings by the SHA256 of their name, which is as good
     as random but always the same. Take 7 recordings per speaker.
  3. Within each half of LibriSpeech, speakers go to "tune" and "held-out" in
     turn, so no voice is in both. A speaker left over at the end is dropped.

Derived sets, made from every accuracy clip:
  noise10, noise5   the same clip with cafeteria noise, 10 or 5 dB below the
                    average power of the clip
  quiet12, quiet20  the last word, up to the end, lowered by 12 or 20 dB

The paused set, listed in paused.json: the 1st and 2nd, 3rd and 4th, 5th and 6th clip
of every speaker, with a pause of 0.6 seconds between them. The pause is the quietest
tenth of a second of the first clip, over and over, forwards and backwards. Two
sentences that were never spoken together make a clean test for lost or repeated
words, but the sentences around a real pause often belong closer together.
"""
import array
import concurrent.futures
import hashlib
import json
import math
import pathlib
import re
import sys

# Python's isolated mode does not look for modules next to this file by itself.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from prepare_clips import (  # noqa: E402
    SAMPLE_RATE, decode, flac_path, flac_seconds, read_transcripts, wav_samples, write_wav)

SPEED_TARGETS = [5, 15, 20]
CLIPS_PER_TARGET = 12
PAUSED_SECONDS = 0.6
BURST_SECONDS, BURST_RANGE, BURST_WORDS, BURST_CLIPS = 1.5, (1.25, 1.75), 4, 24
PAUSE, EDGE, EDGE_DROP_DB = 0.1, SAMPLE_RATE * 30 // 1000, 20

ACCURACY_RANGE = (2, 20)
CLIPS_PER_SPEAKER = 7
LEAST_CLIPS, LEAST_WORDS = 500, 8000

# Whole numbers in units of 1/32768 keep the result identical on every computer.
UNIT_BITS = 15
NOISE_RATIOS = {"noise10": 10.0, "noise5": math.sqrt(10)}  # 10 and 5 dB as power ratios
QUIET_GAINS = {"quiet12": 8231, "quiet20": 3277}  # -12 and -20 dB
RAMP = SAMPLE_RATE // 100  # Lower the volume over 10 ms, so that no click is added.
DERIVED = [*NOISE_RATIOS, *QUIET_GAINS]


def samples_of(raw):
    samples = array.array("h", raw)
    if sys.byteorder == "big":
        samples.byteswap()
    return samples


def power(samples):
    return sum(s * s for s in samples) / max(len(samples), 1)


def name_hash(name):
    return int(hashlib.sha256(name.encode()).hexdigest(), 16)


# --- Derived sets -----------------------------------------------------------

def add_noise(speech, noise, clip_id, ratio):
    """Mixes in a stretch of the noise so that speech power / noise power = ratio."""
    start = name_hash(clip_id) % (len(noise) - len(speech))
    piece = noise[start:start + len(speech)]
    gain = round(math.sqrt(power(speech) / (power(piece) * ratio)) * (1 << UNIT_BITS))
    return array.array("h", [
        max(-32768, min(32767, s + (n * gain >> UNIT_BITS))) for s, n in zip(speech, piece)])


def quieten_end(speech, start, gain):
    """Lowers everything from `start` on, with a short ramp just before it."""
    result = array.array("h", speech)
    full = 1 << UNIT_BITS
    ramp_start = max(0, start - RAMP)
    for index in range(ramp_start, len(result)):
        done = min(index - ramp_start, start - ramp_start)
        level = gain if index >= start else full - (full - gain) * done // max(start - ramp_start, 1)
        result[index] = result[index] * level >> UNIT_BITS
    return result


def quietest(samples, length):
    """The quietest stretch of this length, looked for in steps of a quarter of it."""
    starts = range(0, len(samples) - length + 1, length // 4)
    return min((samples[start:start + length] for start in starts), key=power)


def with_pause(first, second):
    piece = quietest(first, SAMPLE_RATE // 10)
    there_and_back = piece + piece[::-1]
    length = round(PAUSED_SECONDS * SAMPLE_RATE)
    return first + (there_and_back * (length // len(there_and_back) + 1))[:length] + second


def pair_up(clips):
    """The paused set, from the accuracy clips."""
    by_speaker = {}
    for clip in clips:
        by_speaker.setdefault(clip["speaker"], []).append(clip)
    return [{"id": f"{first['id']}+{second['id']}", "first": first["id"], "second": second["id"],
             "speaker": speaker, "split": first["split"],
             "duration_seconds": round(first["duration_seconds"] + PAUSED_SECONDS + second["duration_seconds"], 3),
             "transcript": f"{first['transcript']} {second['transcript']}"}
            for speaker, own in by_speaker.items() for first, second in zip(own[::2], own[1::2])]


def derive(name, clip, speech, noise):
    if name in NOISE_RATIOS:
        return add_noise(speech, noise, clip["id"], NOISE_RATIOS[name])
    return quieten_end(speech, clip["last_word_start"], QUIET_GAINS[name])


# --- Selection --------------------------------------------------------------

def require(count, least, what):
    if count < least:
        sys.exit(f"found only {count} {what}, needed {least}")


def read_alignments(root):
    """Word timings: {clip: [(word, start, end)]}. Pauses are empty words."""
    interval = re.compile(r'xmin = (\S+)\s+xmax = (\S+)\s+text = "(.*)"')
    alignments = {}
    for path in root.rglob("*.TextGrid"):
        # The first tier holds words, the second single sounds.
        words = path.read_text().split('name = "phones"')[0]
        alignments[path.stem] = [(word.upper(), float(start), float(end)) for start, end, word in interval.findall(words)]
    return alignments


def burst_candidates(clip_id, timing):
    """Every run of four words between two real pauses, with where to cut."""
    for first in range(1, len(timing) - BURST_WORDS):
        words = timing[first:first + BURST_WORDS]
        before, after = timing[first - 1], timing[first + BURST_WORDS]
        pauses = [end - start if word == "" else 0 for word, start, end in (before, after)]
        if min(pauses) < PAUSE or any(word == "" for word, _, _ in words):
            continue
        start = words[0][1] - min(PAUSE, pauses[0] / 2)
        end = words[-1][2] + min(PAUSE, pauses[1] / 2)
        if BURST_RANGE[0] <= end - start <= BURST_RANGE[1]:
            yield {"source": clip_id, "speaker": clip_id.split("-")[0],
                   "start": round(start * SAMPLE_RATE), "end": round(end * SAMPLE_RATE),
                   "transcript": " ".join(word for word, _, _ in words)}


def has_quiet_edges(samples):
    limit = power(samples) / 10 ** (EDGE_DROP_DB / 10)
    return power(samples[:EDGE]) <= limit and power(samples[-EDGE:]) <= limit


def select_bursts(root, alignments, excluded):
    candidates = [burst for clip_id in sorted(alignments) if clip_id not in excluded
                  for burst in burst_candidates(clip_id, alignments[clip_id])]
    candidates.sort(key=lambda b: (abs((b["end"] - b["start"]) / SAMPLE_RATE - BURST_SECONDS), b["source"], b["start"]))
    chosen = {}
    for burst in candidates:
        if burst["speaker"] in chosen or len(chosen) == BURST_CLIPS:
            continue
        samples = samples_of(decode(flac_path(root, burst["source"])))[burst["start"]:burst["end"]]
        if has_quiet_edges(samples):
            chosen[burst["speaker"]] = {
                "id": f"{burst['source']}-w{burst['start']}", "target_seconds": BURST_SECONDS,
                "duration_seconds": round(len(samples) / SAMPLE_RATE, 3), **burst}
    require(len(chosen), BURST_CLIPS, "bursts")
    return list(chosen.values())


def select_speed(root, alignments, excluded):
    lengths = {path.stem: flac_seconds(path) for path in root.glob("*/*/*.flac") if path.stem not in excluded}
    transcripts = read_transcripts(root)
    chosen = select_bursts(root, alignments, excluded)
    used = {clip["source"] for clip in chosen}
    for target in SPEED_TARGETS:
        speakers = set()
        for clip_id in sorted(lengths, key=lambda c: (abs(lengths[c] - target), c)):
            speaker = clip_id.split("-")[0]
            if speaker in speakers or clip_id in used or len(speakers) == CLIPS_PER_TARGET:
                continue
            speakers.add(speaker)
            used.add(clip_id)
            chosen.append({"id": clip_id, "target_seconds": target, "duration_seconds": round(lengths[clip_id], 3),
                           "source": clip_id, "speaker": speaker, "transcript": transcripts[clip_id]})
        require(len(speakers), CLIPS_PER_TARGET, f"clips of {target} seconds")
    return chosen


def select_accuracy(librispeech, alignments, excluded):
    chosen = []
    for part in ("test-clean", "test-other"):
        root = librispeech / part
        transcripts = read_transcripts(root)
        by_speaker = {}
        for path in root.glob("*/*/*.flac"):
            words = [entry for entry in alignments.get(path.stem, []) if entry[0]]
            if path.stem in excluded or not ACCURACY_RANGE[0] <= flac_seconds(path) <= ACCURACY_RANGE[1]:
                continue
            if [word for word, _, _ in words] == transcripts[path.stem].split():
                by_speaker.setdefault(path.stem.split("-")[0], []).append((path.stem, words[-1][1]))
        speakers = sorted((s for s in by_speaker if len(by_speaker[s]) >= CLIPS_PER_SPEAKER), key=name_hash)
        for index, speaker in enumerate(speakers[:len(speakers) // 2 * 2]):
            for clip_id, last_word in sorted(by_speaker[speaker], key=lambda c: name_hash(c[0]))[:CLIPS_PER_SPEAKER]:
                chosen.append({"id": clip_id, "part": part, "speaker": speaker,
                               "split": ("tune", "held-out")[index % 2],
                               "duration_seconds": round(flac_seconds(flac_path(root, clip_id)), 3),
                               "last_word_start": round(last_word * SAMPLE_RATE),
                               "transcript": transcripts[clip_id]})
    require(len(chosen), LEAST_CLIPS, "accuracy clips")
    require(sum(len(clip["transcript"].split()) for clip in chosen), LEAST_WORDS, "words")
    return chosen


# --- Writing ----------------------------------------------------------------

def write_speed(librispeech, clip, out):
    samples = samples_of(decode(flac_path(librispeech / "test-clean", clip["source"])))
    if "start" in clip:
        samples = samples[clip["start"]:clip["end"]]
    return {"wav_sha256": write_wav(out / "speed" / f"{clip['id']}.wav", samples.tobytes())}


def write_accuracy(librispeech, clip, noise_path, out):
    """Runs in a process of its own, because mixing in plain Python is slow."""
    noise = samples_of(wav_samples(noise_path.read_bytes()))
    speech = samples_of(decode(flac_path(librispeech / clip["part"], clip["id"])))
    digests = {"wav_sha256": write_wav(out / "clean" / f"{clip['id']}.wav", speech.tobytes())}
    for name in DERIVED:
        digests[name] = write_wav(out / name / f"{clip['id']}.wav", derive(name, clip, speech, noise).tobytes())
    return digests


def write_paused(pair, out):
    first, second = (samples_of(wav_samples((out / "clean" / f"{pair[part]}.wav").read_bytes()))
                     for part in ("first", "second"))
    return write_wav(out / "paused" / f"{pair['id']}.wav", with_pause(first, second).tobytes())


def combined(digests):
    """One checksum for a whole derived set, to keep the manifest readable."""
    return hashlib.sha256("\n".join(digests).encode()).hexdigest()


def save(path, manifest):
    """One clip per line, so that a change to the selection is easy to review."""
    head = json.dumps({key: value for key, value in manifest.items() if key != "clips"}, indent=2)
    clips = ",\n".join("    " + json.dumps(clip) for clip in manifest["clips"])
    path.write_text(f'{head[:-2]},\n  "clips": [\n{clips}\n  ]\n}}\n')


def main():
    if len(sys.argv) not in (6, 7) or sys.argv[1] != ("build" if len(sys.argv) == 6 else "select"):
        sys.exit(__doc__)
    mode, (librispeech, noise, manifests, out) = sys.argv[1], map(pathlib.Path, sys.argv[2:6])
    speed_file, accuracy_file, paused_file = (manifests / f"{name}.json" for name in ("speed", "accuracy", "paused"))
    if mode == "select":
        classic = {clip["id"] for clip in json.loads((manifests / "manifest.json").read_text())["clips"]}
        alignments = read_alignments(pathlib.Path(sys.argv[6]))
        clean = {clip: words for clip, words in alignments.items()
                 if flac_path(librispeech / "test-clean", clip).exists()}
        credit = "LibriSpeech, https://www.openslr.org/12, CC BY 4.0"
        speed = {"source": credit, "clips": select_speed(librispeech / "test-clean", clean, classic)}
        used = classic | {clip["source"] for clip in speed["clips"]}
        accuracy = {"source": credit, "noise": "DEMAND PCAFETER_16k ch01, https://zenodo.org/records/1227121, CC BY 4.0",
                    "clips": select_accuracy(librispeech, alignments, used)}
    else:
        speed, accuracy = json.loads(speed_file.read_text()), json.loads(accuracy_file.read_text())

    pairs = pair_up(accuracy["clips"])
    for name in ("speed", "clean", "paused", *DERIVED):
        (out / name).mkdir(parents=True, exist_ok=True)
    # Four at a time keeps a small Mac usable.
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        speed_jobs = [pool.submit(write_speed, librispeech, clip, out) for clip in speed["clips"]]
        accuracy_jobs = [pool.submit(write_accuracy, librispeech, clip, noise, out) for clip in accuracy["clips"]]
        speed_digests = [job.result() for job in speed_jobs]
        accuracy_digests = [job.result() for job in accuracy_jobs]
        # Made from the clean clips, so only once those are there.
        for pair, digest in zip(pairs, pool.map(write_paused, pairs, [out] * len(pairs))):
            pair["wav_sha256"] = digest
    derived = {name: combined([digests[name] for digests in accuracy_digests]) for name in DERIVED}

    found = [d["wav_sha256"] for d in speed_digests + accuracy_digests]
    clips = speed["clips"] + accuracy["clips"]
    if mode == "select":
        for clip, digest in zip(clips, found):
            clip["wav_sha256"] = digest
        accuracy["derived_sha256"] = derived
        save(speed_file, speed)
        save(accuracy_file, accuracy)
        save(paused_file, {"source": accuracy["source"], "clips": pairs})
    else:
        wrong = [clip["id"] for clip, digest in zip(clips, found) if clip["wav_sha256"] != digest]
        wrong += [name for name in DERIVED if derived[name] != accuracy["derived_sha256"][name]]
        listed = {clip["id"]: clip["wav_sha256"] for clip in json.loads(paused_file.read_text())["clips"]}
        wrong += [pair["id"] for pair in pairs if listed.get(pair["id"]) != pair["wav_sha256"]]
        if wrong:
            sys.exit(f"these differ from the manifest: {', '.join(wrong)}")
    print(f"{len(speed['clips'])} speed clips and {len(accuracy['clips'])} accuracy clips ready")


if __name__ == "__main__":
    main()
