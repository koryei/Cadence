"""Turns the Voice Arena test split into the WAV files the engine reads, and a list of clips.

    extract.py --parquet vendor/voicearena/test.parquet --out vendor/voicearena

The sound is written by `write_wav` in `bench/scripts/prepare_clips.py`, the same
function the accuracy clips come from, so every file is 16 kHz, mono, 16-bit with
a plain header, and there is no second way of writing sound in this repository.
The recordings in the dataset are 44.1 kHz FLAC, so `decode` there is what turns
them into that shape.

**Licence.** The dataset is CC BY-NC-4.0: not for commercial use, and not to be
redistributed. This writes it into `vendor/`, which git ignores, and the list of
clips it makes holds the reference texts, so the list is never committed either.
Nothing derived from the recordings belongs in the repository.
"""
import argparse
import hashlib
import json
import pathlib
import sys
import tempfile
import wave

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "bench/scripts"))
from prepare_clips import SAMPLE_RATE, decode, write_wav  # noqa: E402

SOURCE = "https://huggingface.co/datasets/VoiceArena/Dictation_Dataset (data/test-00000-of-00001.parquet)"
LICENCE = ("CC BY-NC-4.0. Public test split of the Voice Arena Dictation Dataset, by Voice Arena. "
           "Not for commercial use, and not to be redistributed: the recordings, the reference texts "
           "and anything derived from them stay out of this repository.")
FIELDS = ("id", "domain", "spoken_text", "intended_text", "audio_length_s", "speaker_id",
          "gender", "age", "current_city")
# A decode that kept the wrong speed would change the length, so the length is checked.
LENGTH_TOLERANCE = 0.1


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rows(parquet):
    """Every clip in the file, as plain records."""
    try:
        import pyarrow.parquet as pq
    except ImportError:
        sys.exit("extract.py needs pyarrow: pip install pyarrow (see README.md)")
    return pq.read_table(parquet, columns=list(FIELDS) + ["audio"]).to_pylist()


def write_clip(row, clips):
    """Writes one clip and returns the checksum of the WAV it made."""
    with tempfile.NamedTemporaryFile(suffix=".flac") as temporary:
        temporary.write(row["audio"]["bytes"])
        temporary.flush()
        samples = decode(temporary.name)
    return write_wav(clips / f"{row['id']}.wav", samples)


def check_clip(path, wanted_seconds):
    """Reads a written clip back and returns its length, or says what is wrong with it."""
    with wave.open(str(path)) as f:
        shape = (f.getframerate(), f.getnchannels(), f.getsampwidth())
        seconds = f.getnframes() / f.getframerate()
    if shape != (SAMPLE_RATE, 1, 2):
        raise ValueError(f"{path.name} is {shape}, expected ({SAMPLE_RATE}, 1, 2): 16 kHz mono 16-bit")
    if abs(seconds - wanted_seconds) > LENGTH_TOLERANCE:
        raise ValueError(f"{path.name} is {seconds:.2f} s, but the dataset says {wanted_seconds:.2f} s")
    return seconds


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--parquet", type=pathlib.Path, default=ROOT / "vendor/voicearena/test.parquet")
    parser.add_argument("--out", type=pathlib.Path, default=ROOT / "vendor/voicearena")
    args = parser.parse_args()

    if not args.parquet.exists():
        sys.exit(f"{args.parquet} is missing. bench/voicearena/setup.sh fetches it, and its licence forbids committing it.")
    clips = args.out / "clips"
    clips.mkdir(parents=True, exist_ok=True)

    records, kept = [], 0.0
    for row in rows(args.parquet):
        path = clips / f"{row['id']}.wav"
        digest = write_clip(row, clips)
        kept += check_clip(path, row["audio_length_s"])
        records.append({
            "id": row["id"],
            "domain": row["domain"],
            "reference": row["intended_text"],
            "spoken": row["spoken_text"],
            "duration_seconds": round(row["audio_length_s"], 3),
            "speaker_id": row["speaker_id"],
            "gender": row["gender"],
            "age": row["age"],
            "current_city": row["current_city"],
            "wav_sha256": digest,
        })

    manifest = {
        "source": SOURCE,
        "licence": LICENCE,
        "parquet_sha256": sha256(args.parquet),
        "clips": records,
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"{len(records)} clips, {len({r['speaker_id'] for r in records})} speakers, "
          f"{kept / 60:.1f} minutes, in {clips}")
    print(f"every file is {SAMPLE_RATE} Hz, mono, 16-bit, and its length matches the dataset")
    print(f"list of clips: {args.out / 'manifest.json'} (not committed: it holds the reference texts)")


if __name__ == "__main__":
    main()
