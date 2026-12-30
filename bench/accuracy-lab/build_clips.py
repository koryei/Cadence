"""Builds the accuracy clips the lab reads, and checks them against the lists.

    build_clips.py --librispeech vendor/librispeech/LibriSpeech \
        --manifests bench/clips --out vendor/accuracy-lab [--sets clean] [--noise NOISE.wav]

`clean` needs nothing but LibriSpeech. `noise10`, `noise5`, `quiet12` and
`quiet20` also need the DEMAND recording, which bench/scripts/setup_perf.sh
downloads. Every clean clip is compared with the checksum in accuracy.json, so a
clip that comes out different stops the script instead of quietly changing a
result. The derived sets cannot be compared one by one - the lists hold one
checksum for a whole set - so they are checked by set.

The sound is made with the same code as bench/scripts/prepare_perf_clips.py, so
the files are identical to the ones PerfBench uses.
"""
import argparse
import concurrent.futures
import hashlib
import json
import pathlib
import sys

LAB = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(LAB.parent / "scripts"))
from prepare_clips import decode, flac_path, wav_samples, write_wav  # noqa: E402
from prepare_perf_clips import DERIVED, derive, samples_of  # noqa: E402


def build_one(job):
    """Writes one clip in every wanted set, and returns the checksums it made."""
    librispeech, clip, sets, noise_path, out = job
    speech = samples_of(decode(flac_path(librispeech / clip["part"], clip["id"])))
    made = {"clean": write_wav(out / "clean" / f"{clip['id']}.wav", speech.tobytes())}
    needed = [name for name in sets if name != "clean"]
    if needed:
        noise = samples_of(wav_samples(noise_path.read_bytes()))
        for name in needed:
            made[name] = write_wav(out / name / f"{clip['id']}.wav", derive(name, clip, speech, noise).tobytes())
    return clip["id"], made


def combined(digests):
    """The same whole-set checksum that accuracy.json holds for a derived set."""
    return hashlib.sha256("\n".join(digests).encode()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--librispeech", type=pathlib.Path, required=True, help="the folder that holds test-clean and test-other")
    parser.add_argument("--manifests", type=pathlib.Path, default=LAB.parent / "clips")
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--sets", default="clean", help="clean, and any of noise10, noise5, quiet12, quiet20")
    parser.add_argument("--noise", type=pathlib.Path, help="DEMAND PCAFETER ch01.wav, needed for the noise and quiet sets")
    args = parser.parse_args()

    sets = [name for name in args.sets.split(",") if name]
    if "clean" not in sets:
        sets.insert(0, "clean")
    unknown = [name for name in sets if name not in ("clean", *DERIVED)]
    if unknown:
        sys.exit(f"unknown set {unknown[0]}: choose from clean, {', '.join(DERIVED)}")
    if any(name != "clean" for name in sets) and not args.noise:
        sys.exit("the noise and quiet sets need --noise, which bench/scripts/setup_perf.sh downloads")

    manifest = json.loads((args.manifests / "accuracy.json").read_text())
    clips = manifest["clips"]
    for name in sets:
        (args.out / "clips" / name).mkdir(parents=True, exist_ok=True)
    args.out.joinpath("clips").mkdir(exist_ok=True)
    (args.out / "clips/accuracy.json").write_text((args.manifests / "accuracy.json").read_text())

    jobs = [(args.librispeech, clip, sets, args.noise, args.out / "clips") for clip in clips]
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        made = dict(pool.map(build_one, jobs))

    wrong = [clip["id"] for clip in clips if made[clip["id"]]["clean"] != clip["wav_sha256"]]
    for name in sets:
        if name == "clean":
            continue
        if combined([made[clip["id"]][name] for clip in clips]) != manifest["derived_sha256"][name]:
            wrong.append(name)
    if wrong:
        sys.exit(f"{len(wrong)} did not match the list: {', '.join(wrong[:5])}")

    words = sum(len(clip["transcript"].split()) for clip in clips)
    print(f"{len(clips)} clips, {words} words, in {args.out / 'clips'} ({', '.join(sets)}), all identical to the list")


if __name__ == "__main__":
    main()
