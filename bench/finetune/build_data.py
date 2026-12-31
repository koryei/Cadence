"""Builds the training and validation windows, on this computer, without spending anything.

    build_data.py ami | libritts | synthetic | pairs | check     [--data vendor/finetune]

A window is up to 30 seconds of sound, as the engine hears it, with what was said, what was
meant, and the time of each sentence. Three sources, and no others:

- **ami**: real meetings (CC BY 4.0). In 40 of them people marked by hand which words were
  hesitations, stutters, or words the speaker replaced. Those are left out of the meant text.
- **libritts**: LibriTTS-R audiobooks (CC BY 4.0). Nothing is left out. It teaches the model to
  leave normal speech alone.
- **synthetic**: our own scripts (scripts.py), read by Kokoro voices (Apache 2.0).

Speakers, voices and sentence frames of the validation set are never in the training set.
The Voice Arena clips are used for one thing: `check` stops if any run of eight words from
them is in our data. Everything is written to vendor/, which git ignores.
"""
import argparse
import collections
import io
import json
import multiprocessing
import pathlib
import random
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import scripts  # noqa: E402
from unsaid import is_number_word, score, unsaid  # noqa: E402

RATE = 16000
WINDOW = 30.0
CUT_SHARE = 0.10          # training windows that end in the middle of a sentence
LONG_SHARE = 0.10         # validation recordings that need more than one window
NITE = "{http://nite.sourceforge.net/}"
AMI_VALIDATION = ("ES2008", "IS1009")                # four people each, in no other meeting
VOICES = {"train": """af_alloy af_aoede af_bella af_heart af_jessica af_kore af_nicole af_river af_sarah af_sky am_adam am_echo
am_eric am_fenrir am_michael am_onyx am_puck bf_alice bf_emma bf_isabella bm_daniel bm_fable bm_george""".split(),
          "validation": "af_nova am_liam bf_lily bm_lewis".split()}
SPACE = " "


class Sentence:
    def __init__(self, start, end, said, meant):
        self.start, self.end, self.said, self.meant = start, end, said, meant


class Writer:
    """Appends windows to NAME.PART.jsonl and their sound to NAME.PART.pcm."""

    def __init__(self, folder, name, part, piece=""):
        self.name, self.part, self.piece, self.at, self.count = name, part, piece, 0, 0
        self.rows = (folder / f"{name}{piece}.{part}.jsonl").open("w", buffering=1)  # a line at a time, so a stop loses little
        self.sound = (folder / f"{name}{piece}.{part}.pcm").open("wb")

    def add(self, speaker, pcm, sentences, cut=None):
        """`cut` is the time at which a sentence starts that the window does not hold to its end."""
        said, meant = (SPACE.join(filter(None, (getattr(s, k) for s in sentences))) for k in ("said", "meant"))
        row = {"id": f"{self.name}{self.piece}-{self.part}-{self.count}", "source": self.name, "speaker": speaker, "at": self.at,
               "samples": len(pcm), "said": said, "meant": meant, "cut": cut,
               "sentences": [[round(s.start, 2), round(s.end, 2), s.meant] for s in sentences if s.meant]}
        self.sound.write(pcm.astype("<i2").tobytes())
        self.sound.flush()  # the sound first, so that every row has its sound
        self.rows.write(json.dumps(row) + "\n")
        self.at += len(pcm)
        self.count += 1

    def close(self):
        self.rows.close()
        self.sound.close()
        print(f"{self.name}.{self.part}: {self.count} windows, {self.at / RATE / 3600:.2f} h", flush=True)


def windows(sentences, r, part):
    """Splits sentences that follow each other into windows. Yields (start, end, whole ones, cut)."""
    i = 0
    while i < len(sentences):
        kind = r.random()
        cut, long = part == "train" and kind < CUT_SHARE, part == "validation" and kind < LONG_SHARE
        limit = WINDOW if cut else r.uniform(35, 55) if long else r.choice([r.uniform(3, 12), r.uniform(8, 20), r.uniform(18, 29)])
        begin, j = max(0, sentences[i].start - r.uniform(0.05, 0.4)), i
        while j < len(sentences) and sentences[j].end + 0.1 - begin <= limit and (j == i or sentences[j].start - sentences[j - 1].end < 2):
            j += 1
        if cut and i < j < len(sentences) and sentences[j].start - begin < WINDOW - 0.5 and sentences[j].start - sentences[j - 1].end < 2:
            yield begin, begin + WINDOW, sentences[i:j], sentences[j].start - begin
        elif j > i:
            after = sentences[j].start if j < len(sentences) else sentences[j - 1].end + 0.6
            end = min(sentences[j - 1].end + r.uniform(0.1, 0.6), max(after, sentences[j - 1].end + 0.05))
            yield begin, end if long else min(end, begin + WINDOW), sentences[i:j], None
        i = max(j, i + 1)


def shifted(sentences, begin):
    return [Sentence(s.start - begin, s.end - begin, s.said, s.meant) for s in sentences]


def has_big_number(text):
    """Books and meetings spell numbers out, and Cadence should not learn that style."""
    spelled = {"one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "first", "second", "third", "oh", "o", "point", "points", "seconds"}
    return any(is_number_word(w) and w not in spelled for w in re.findall(r"[a-z0-9]+", text.lower()))


# --- AMI --------------------------------------------------------------------

HESITATIONS = {"uh", "um", "er", "erm", "eh", "ah", "mm", "hmm"}
MARKERS = {"you know", "i mean", "like"}       # "so", "well" and "sort of" stay: they carry meaning


def identifiers(link):
    found = re.findall(r"id\(([^)]*)\)", link)
    if len(found) == 1:
        return found
    first, last = (int(re.search(r"(\d+)$", x)[1]) for x in found)
    return [re.sub(r"\d+$", "", found[0]) + str(n) for n in range(first, last + 1)]


def left_out(root, kinds, text):
    """The identifiers of the words that the annotators marked and that Cadence may leave out."""
    out = set()

    def words_of(element):
        return [i for child in element.iter(NITE + "child") for i in identifiers(child.get("href"))]

    for element in root.iter("dsfl"):
        pointer = element.find(NITE + "pointer[@role='dsfl-type']")
        kind = kinds.get(re.search(r"id\(([^)]*)\)", pointer.get("href"))[1]) if pointer is not None else None
        inside = words_of(element)
        plain = [text.get(i, "").lower().strip(".,?!") for i in inside]
        if kind in ("reparandum", "stutter"):
            out.update(inside)
        elif kind == "hesit":
            out.update(i for i, w in zip(inside, plain) if w in HESITATIONS)
        elif kind == "dm" and SPACE.join(filter(None, plain)) in MARKERS:
            out.update(inside)
    return out


def american(word):
    plain = score.SPELLING.get(word.lower())
    return word if not plain or not word.isascii() else plain.capitalize() if word[0].isupper() else plain


def americanised(text):
    """The spelling Whisper writes, so that the books do not teach it another one."""
    return re.sub(r"[A-Za-z]+", lambda m: american(m[0]), re.sub(r"\b([Pp])er cent\b", r"\1ercent", text))


def tidy(tokens):
    """The meant sentence from [(text, is a mark)]: no stray commas, and a capital to begin with."""
    out = ""
    for text, mark in tokens:
        if mark:
            if out and out[-1] == "," and text in ".?!":
                out = out[:-1]
            if out and out[-1] not in ",.?!":
                out += text
        else:
            out += (SPACE if out else "") + text
    out = out.rstrip(",")
    return out[:1].upper() + out[1:]


def ami_speaker(archive, meeting, agent):
    """Every sentence of one person, or None in place of a stretch that cannot be used."""
    kinds = dict(re.findall(r'nite:id="(ami_dsfl_\d+)" name="(\w+)"', archive.read("ontologies/dsfl-types.xml").decode("latin1")))
    elements = list(ET.fromstring(archive.read(f"words/{meeting}.{agent}.words.xml")))
    text = {e.get(NITE + "id"): e.text or "" for e in elements if e.tag == "w"}
    drop = left_out(ET.fromstring(archive.read(f"disfluency/{meeting}.{agent}.disfluency.xml")), kinds, text)
    out, now = [], []

    def finish():
        spoken = [e for e in now if not e.get("punc")]
        now_tokens = [(american(e.text.replace("_", "")), bool(e.get("punc"))) for e in now
                      if e.get("punc") or (e.get(NITE + "id") not in drop and e.get("trunc") != "true" and e.text.lower() not in HESITATIONS)]
        if spoken and all(e.get("starttime") and e.get("endtime") for e in spoken):
            said = SPACE.join(e.text.replace("_", "") for e in spoken)
            meant = tidy(now_tokens) if any(not mark for _, mark in now_tokens) else ""
            out.append(None if has_big_number(said) else Sentence(float(spoken[0].get("starttime")), float(spoken[-1].get("endtime")), said, meant))
        elif spoken:
            out.append(None)
        now.clear()

    for e in elements:
        if e.tag in ("gap", "vocalsound", "nonvocalsound"):  # something was heard that has no words
            finish()
            if e.tag == "gap":
                out.append(None)
        elif e.tag == "w" and e.text:
            now.append(e)
            if e.get("punc") and e.text in ".?!":
                finish()
    finish()
    return out


def runs(sentences):
    """Splits at the stretches that cannot be used and where the times are out of order."""
    run = []
    for s in sentences:
        if s is None or (run and s.start < run[-1].end - 0.05):
            if run:
                yield run
            run = [] if s is None else [s]
        else:
            run.append(s)
    if run:
        yield run


def read_pcm(source):
    import soundfile
    sound, rate = soundfile.read(source, dtype="float32")
    return resample(sound if sound.ndim == 1 else sound[:, 0], rate)


def resample(sound, rate):
    from scipy.signal import resample_poly
    if rate != RATE:
        sound = resample_poly(sound, RATE // 8000, rate // 8000)
    return np.clip(np.round(np.asarray(sound) * 32767), -32768, 32767).astype(np.int16)


def build_ami(data):
    out = {part: Writer(data / "windows", "ami", part) for part in ("train", "validation")}
    r = random.Random(1)
    with zipfile.ZipFile(data / "ami/manual.zip") as archive:
        meetings = ET.fromstring(archive.read("corpusResources/meetings.xml"))
        for meeting in meetings.iter("meeting"):
            name = meeting.get("observation")
            for person in meeting.iter("speaker"):
                agent = person.get(NITE + "agent") or person.get("nxt_agent")
                wav = data / f"ami/audio/{name}.Headset-{person.get('channel')}.wav"
                if f"disfluency/{name}.{agent}.disfluency.xml" not in archive.namelist() or not wav.exists():
                    continue
                part = "validation" if name.startswith(AMI_VALIDATION) else "train"
                sound = read_pcm(wav)
                for run in runs(ami_speaker(archive, name, agent)):
                    for begin, end, inside, cut in windows(run, r, part):
                        inside = shifted(inside, begin)
                        # "Yeah." by itself teaches nothing, and there are thousands of them.
                        if sum(len(s.meant.split()) for s in inside) >= 5 and end * RATE <= len(sound):
                            out[part].add(person.get("global_name"), sound[int(begin * RATE):int(end * RATE)], inside, cut)
    for writer in out.values():
        writer.close()


# --- LibriTTS-R -------------------------------------------------------------

def build_libritts(data, hours):
    import pyarrow.parquet as pq
    r = random.Random(2)
    for part, prefix in (("train", "train."), ("validation", "dev.")):
        writer = Writer(data / "windows", "libritts", part)
        wanted = hours if part == "train" else 1.2
        files = sorted((data / "libritts").glob(prefix + "*.parquet"))
        for number, file in enumerate(files):
            chapters = collections.defaultdict(list)
            for batch in pq.ParquetFile(file).iter_batches(64):
                for row in batch.to_pylist():
                    chapters[row["speaker_id"], row["chapter_id"]].append(row)
            order = sorted(chapters)
            r.shuffle(order)
            for speaker, chapter in order:
                if writer.at / RATE / 3600 >= wanted * (number + 1) / len(files):
                    break
                clips, sentences, at = [], [], 0.0
                for row in sorted(chapters[speaker, chapter], key=lambda row: row["id"]):
                    said, meant = row["text_normalized"].replace("’", "'"), row["text_original"].replace("’", "'")
                    meant = americanised(meant)
                    if re.search(r"--|[\[\](){}_\"“”*/:;‘]|\d|\b[A-Z]{2,}\b", said + meant) or has_big_number(said) or unsaid(meant, said)[0]:
                        continue
                    sound = read_pcm(io.BytesIO(row["audio"]["bytes"]))
                    clips.append(sound)
                    sentences.append(Sentence(at, at + len(sound) / RATE, said, meant))
                    pause = np.zeros(int(r.uniform(0.1, 0.5) * RATE), np.int16)
                    clips.append(pause)
                    at += (len(sound) + len(pause)) / RATE
                if not sentences:
                    continue
                whole = np.concatenate(clips)
                for begin, end, inside, cut in windows(sentences, r, part):
                    writer.add("libri-" + speaker, whole[int(begin * RATE):int(end * RATE)], shifted(inside, begin), cut)
        writer.close()


# --- Synthetic --------------------------------------------------------------

def open_voice(models):
    global VOICE
    import onnxruntime
    from kokoro_onnx import Kokoro
    options = onnxruntime.SessionOptions()
    options.intra_op_num_threads = options.inter_op_num_threads = 1  # many workers, one processor each
    session = onnxruntime.InferenceSession(str(models / "kokoro-v1.0.onnx"), options, providers=["CPUExecutionProvider"])
    VOICE = Kokoro.from_session(session, str(models / "voices-v1.0.bin"))


def in_sentences(text):
    # Not after "a.m." or "Mr.", which are followed by more of the same sentence.
    return re.split(r"(?<=[.?!])(?<!\b[ap]\.m\.)(?<!\bMr\.)(?<!\bDr\.) +(?=[A-Z])", text.strip())


def honest(said, meant):
    """A written pair as [(said, meant)] a sentence each, or None if it may not be used.

    Every sentence must still be there, and may hold only words that were said in it.
    """
    pairs = list(zip(in_sentences(said), in_sentences(meant)))
    if len(in_sentences(said)) != len(in_sentences(meant)):
        # A dictation is then one stretch of text, but only if it is one sentence that is meant.
        pairs = [(said.strip(), meant.strip())] if len(in_sentences(meant)) == 1 and len(in_sentences(said)) == 1 else []
    return pairs if pairs and all(m and not unsaid(m, s)[0] for s, m in pairs) else None


def read_pairs(folder, count):
    """Pairs that were written by hand or by another tool, checked one by one and drawn evenly from each file."""
    files, refused = [], 0
    for path in sorted(folder.glob("*.jsonl")):
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        good = [pairs for row in rows if (pairs := honest(row["said"], row["meant"]))]
        refused += len(rows) - len(good)
        random.Random(path.name).shuffle(good)
        files.append(good)
    print(f"{sum(map(len, files))} pairs may be used, {refused} were refused", flush=True)
    longest = max(map(len, files))
    return [good[i] for i in range(longest) for good in files if i < len(good)][:count]


def speak(job):
    """One dictation: its sound, and its sentences with their times."""
    part, seed, more = job
    r = random.Random(f"{part}-{seed}")
    voice, speed = r.choice(VOICES[part]), r.uniform(0.9, 1.3)
    clips, sentences, at = [np.zeros(int(r.uniform(0.1, 0.5) * RATE), np.int16)], [], 0.0
    at = len(clips[0]) / RATE
    for said, meant in more if isinstance(more, list) else scripts.dictation(r, part, more):
        sound, rate = VOICE.create(said, voice=voice, speed=speed, lang="en-gb" if voice[0] == "b" else "en-us")
        sound = resample(sound, rate)
        pause = np.zeros(int(r.uniform(0.1, 0.8) * RATE), np.int16)
        clips += [sound, pause]
        sentences.append(Sentence(at, at + len(sound) / RATE, said, meant))
        at += (len(sound) + len(pause)) / RATE
    return voice, np.concatenate(clips), sentences


def build_synthetic(data, first, count, workers, models):
    with multiprocessing.Pool(workers, open_voice, (models,)) as pool:
        for part, start, number in (("validation", 0, 260), ("train", first, count)):
            if first and part == "validation":
                continue
            writer = Writer(data / "windows", "synthetic", part, f"-{first}" if first else "")
            for voice, sound, sentences in pool.imap(speak, [(part, seed, first > 0) for seed in range(start, number)], chunksize=4):
                if len(sound) <= WINDOW * RATE or part == "validation":
                    writer.add(voice, sound, sentences)
                if writer.count % 200 == 0:
                    print(f"  {writer.count} of {number}, {writer.at / RATE / 3600:.2f} h", flush=True)
            writer.close()


def build_pairs(data, folder, count, workers, models):
    pairs = read_pairs(folder, count)
    with multiprocessing.Pool(workers, open_voice, (models,)) as pool:
        writer = Writer(data / "windows", "synthetic", "train", "-pairs")
        for voice, sound, sentences in pool.imap(speak, [("train", f"pair-{i}", pair) for i, pair in enumerate(pairs)], chunksize=4):
            if len(sound) <= WINDOW * RATE:
                writer.add(voice, sound, sentences)
        writer.close()


# --- Checks -----------------------------------------------------------------

def runs_of(text, size):
    text = score.words(text)
    return {tuple(text[i:i + size]) for i in range(len(text) - size + 1)}


def short_leak(row, known):
    """A whole sentence of five to seven words that stands in a test clip. Shorter ones, such as
    "Thank you very much", are everyday phrases and prove nothing."""
    for sentence in [row["said"], *(text for _, _, text in row["sentences"])]:
        words = tuple(score.words(sentence))
        if 5 <= len(words) < 8 and words in known[len(words)]:
            return " ".join(words)
    return None


def check(data, manifest):
    """Stops if a target holds a word nobody said, if a person is on both sides, or if a test clip leaked."""
    clips = json.loads(manifest.read_text())["clips"]
    known = {size: set().union(*(runs_of(c[key], size) for c in clips for key in ("reference", "spoken"))) for size in (5, 6, 7, 8)}
    people, faults = collections.defaultdict(set), []
    for path in sorted((data / "windows").glob("*.jsonl")):
        part = path.name.split(".")[1]
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        people[part] |= {row["speaker"] for row in rows}
        left = said = 0
        for row in rows:
            if row["source"] not in ("ami", "libritts", "synthetic"):
                faults.append(f"{row['id']}: {row['source']} is not an approved source")
            if unsaid(row["meant"], row["said"])[0]:
                faults.append(f"{row['id']}: the meant text holds a word nobody said")
            if runs_of(row["said"], 8) & known[8] or runs_of(row["meant"], 8) & known[8]:
                faults.append(f"{row['id']}: shares eight words in a row with a Voice Arena clip")
            elif short_leak(row, known):
                faults.append(f"{row['id']}: a whole sentence stands in a Voice Arena clip")
            left, said = left + len(row["meant"].split()), said + len(row["said"].split())
        hours = sum(row["samples"] for row in rows) / RATE / 3600
        print(f"{path.stem}: {len(rows)} windows, {hours:.2f} h, {len({row['speaker'] for row in rows})} speakers, "
              f"{said} words said, {left} meant, {sum(row['cut'] is not None for row in rows)} cut")
    if both := people["train"] & people["validation"]:
        faults.append(f"on both sides: {sorted(both)}")
    print(f"{len(faults)} faults")
    for fault in faults[:20]:
        print(" ", fault)
    return not faults


def main():
    root = HERE.parents[1]
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["ami", "libritts", "synthetic", "pairs", "check"])
    parser.add_argument("--data", type=pathlib.Path, default=root / "vendor/finetune")
    parser.add_argument("--voicearena", type=pathlib.Path, default=root / "vendor/voicearena/manifest.json")
    parser.add_argument("--voice-models", type=pathlib.Path, help="the folder with kokoro-v1.0.onnx and voices-v1.0.bin")
    parser.add_argument("--pairs", type=pathlib.Path, help="pairs: a folder of .jsonl files with `said` and `meant`")
    parser.add_argument("--hours", type=float, default=12, help="libritts: hours of training sound")
    parser.add_argument("--count", type=int, default=2600, help="synthetic: training dictations")
    parser.add_argument("--first", type=int, default=0, help="synthetic: a second set from this number on, in files of its own (see scripts.dictation)")
    parser.add_argument("--workers", type=int, default=10)
    args = parser.parse_args()
    (args.data / "windows").mkdir(parents=True, exist_ok=True)
    if args.what == "ami":
        build_ami(args.data)
    elif args.what == "libritts":
        build_libritts(args.data, args.hours)
    elif args.what == "synthetic":
        build_synthetic(args.data, args.first, args.count, args.workers, args.voice_models)
    elif args.what == "pairs":
        build_pairs(args.data, args.pairs, args.count, args.workers, args.voice_models)
    elif not check(args.data, args.voicearena):
        sys.exit("The data must not be used.")


if __name__ == "__main__":
    main()
