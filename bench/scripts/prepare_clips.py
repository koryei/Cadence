"""Builds the benchmark's speech clips from LibriSpeech test-clean.

    prepare_clips.py build  LIBRISPEECH_TEST_CLEAN MANIFEST OUT_FOLDER
    prepare_clips.py select LIBRISPEECH_TEST_CLEAN MANIFEST OUT_FOLDER

"build" recreates the clips listed in the manifest and checks that every one is
identical to the original. "select" picks the clips again and rewrites the
manifest; it is only needed to change the rule below.

The selection rule, fixed before any clip was timed:
  1. Consider every test-clean recording from 3 to 20 seconds long.
  2. For each target length in TARGET_SECONDS, take the recordings closest to it.
  3. Use each speaker at most once. Settle ties by recording name.
"""
import hashlib
import json
import pathlib
import struct
import subprocess
import sys
import tempfile
import wave

SAMPLE_RATE = 16_000
TARGET_SECONDS = [3, 5, 7.5, 10, 12.5, 15, 17.5, 20]
CLIPS_PER_TARGET = 3
SHORTEST, LONGEST = 3, 20


def flac_seconds(path):
    """Reads the length from the start of a FLAC file without decoding it."""
    header = path.open("rb").read(26)
    if header[:4] != b"fLaC":
        raise ValueError(f"{path} is not a FLAC file")
    # 20 bits of sample rate, 3 of channels, 5 of sample size, 36 of sample count.
    packed = int.from_bytes(header[18:26], "big")
    rate, samples = packed >> 44, packed & ((1 << 36) - 1)
    if rate != SAMPLE_RATE:
        raise ValueError(f"{path} is {rate} Hz, expected {SAMPLE_RATE}")
    return samples / rate


def read_transcripts(root):
    transcripts = {}
    for path in root.glob("*/*/*.trans.txt"):
        for line in path.read_text().splitlines():
            clip_id, text = line.split(" ", 1)
            transcripts[clip_id] = text
    return transcripts


def select(root):
    transcripts = read_transcripts(root)
    lengths = {path.stem: flac_seconds(path) for path in root.glob("*/*/*.flac")}
    candidates = [clip for clip in sorted(lengths) if SHORTEST <= lengths[clip] <= LONGEST and clip in transcripts]
    used_speakers, chosen = set(), []
    for target in TARGET_SECONDS:
        taken = 0
        for clip in sorted(candidates, key=lambda c: (abs(lengths[c] - target), c)):
            speaker = clip.split("-")[0]
            if speaker in used_speakers:
                continue
            used_speakers.add(speaker)
            chosen.append({"id": clip, "speaker": speaker, "target_seconds": target,
                           "duration_seconds": round(lengths[clip], 3), "transcript": transcripts[clip]})
            taken += 1
            if taken == CLIPS_PER_TARGET:
                break
        if taken < CLIPS_PER_TARGET:
            sys.exit(f"only {taken} clips available near {target} s")
    return chosen


def wav_samples(contents):
    """Returns the sound samples from the bytes of a WAV file."""
    position = 12
    while position + 8 <= len(contents):
        name, size = struct.unpack_from("<4sI", contents, position)
        if name == b"data":
            return contents[position + 8:position + 8 + size]
        position += 8 + size + size % 2
    raise ValueError("WAV file has no sound data")


def decode(flac):
    """Returns the 16 kHz mono 16-bit samples of a FLAC file.

    FLAC loses nothing, so Apple's tool and ffmpeg give identical samples. The
    manifests are made on Linux with ffmpeg and the Mac needs only its own tool.
    """
    if sys.platform != "darwin":
        return subprocess.run(["ffmpeg", "-v", "error", "-i", flac, "-f", "s16le", "-ac", "1",
                               "-ar", str(SAMPLE_RATE), "-"], check=True, stdout=subprocess.PIPE).stdout
    with tempfile.TemporaryDirectory() as folder:
        temporary = pathlib.Path(folder) / "clip.wav"
        subprocess.run(["/usr/bin/afconvert", "-f", "WAVE", "-d", f"LEI16@{SAMPLE_RATE}", "-c", "1",
                        flac, temporary], check=True)
        return wav_samples(temporary.read_bytes())


def write_wav(path, samples):
    """Writes a plain WAV and returns its SHA256.

    afconvert's own files have an "extensible" header, which the engine does not
    accept, so the samples always get the plain header it needs.
    """
    with wave.open(str(path), "wb") as target:
        target.setparams((1, 2, SAMPLE_RATE, 0, "NONE", ""))
        target.writeframes(samples)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def flac_path(root, clip_id):
    speaker, chapter, _ = clip_id.split("-")
    return root / speaker / chapter / f"{clip_id}.flac"


def convert(root, clip_id, out):
    """Writes one clip as a plain 16 kHz mono 16-bit WAV and returns its SHA256."""
    return write_wav(out / f"{clip_id}.wav", decode(flac_path(root, clip_id)))


def main():
    if len(sys.argv) != 5 or sys.argv[1] not in ("build", "select"):
        sys.exit(__doc__)
    mode, root, manifest, out = sys.argv[1], *map(pathlib.Path, sys.argv[2:])
    out.mkdir(parents=True, exist_ok=True)
    clips = select(root) if mode == "select" else json.loads(manifest.read_text())["clips"]
    for clip in clips:
        digest = convert(root, clip["id"], out)
        if mode == "build" and digest != clip["wav_sha256"]:
            sys.exit(f"{clip['id']} differs from the manifest")
        clip["wav_sha256"] = digest
    if mode == "select":
        source = "LibriSpeech test-clean, https://www.openslr.org/12, CC BY 4.0"
        manifest.write_text(json.dumps({"source": source, "clips": clips}, indent=2) + "\n")
    print(f"{len(clips)} clips ready")


if __name__ == "__main__":
    main()
