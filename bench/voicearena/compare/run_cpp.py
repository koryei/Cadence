"""Runs one ggml model over the clips with whisper.cpp's command line tools, on the CPU.

    run_cpp.py --binary whisper-cli --model ggml-small.en.bin --manifest ... --clips ... --out ...

One process loads the model once and reads every clip, so its peak resident
memory covers loading and the longest clip. It is a Linux figure, not a Mac one.
A stopped run can be started again: clips that already have text are skipped.

Whisper models are run the way Cadence's engine decides words: the likeliest
piece each time, no retries, and no text carried from one window to the next.
`parakeet-cli` has none of those settings.
"""
import argparse
import os
import pathlib
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import clipset  # noqa: E402

GREEDY = ["-l", "en", "-bs", "1", "-bo", "1", "-nf", "-mc", "0"]


def peak_kib(command):
    """Runs the command and returns its own peak resident memory."""
    process = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    errors = process.stderr.read()
    _, status, usage = os.wait4(process.pid, 0)
    process.returncode = os.waitstatus_to_exitcode(status)
    if process.returncode:
        raise SystemExit(f"{command[0]} failed:\n{errors.decode(errors='replace')[-2000:]}")
    return usage.ru_maxrss


def link_clips(clips, folder):
    """A link to each clip in this run's own folder, where the tool writes its text beside it."""
    folder.mkdir(parents=True, exist_ok=True)
    links = {}
    for clip, wav, _ in clips:
        links[clip] = folder / wav.name
        if not links[clip].is_symlink():
            links[clip].symlink_to(wav.resolve())
    return links


def text_file(link):
    return pathlib.Path(f"{link}.txt")


def read(link):
    """The clip's text, one segment on each line."""
    lines = [line.strip() for line in text_file(link).read_text(errors="replace").splitlines()]
    return "\n".join(line for line in lines if line)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    clipset.arguments(parser)
    parser.add_argument("--binary", type=pathlib.Path, required=True)
    parser.add_argument("--model", type=pathlib.Path, required=True)
    parser.add_argument("--threads", type=int, default=8)
    args = parser.parse_args()

    clips = clipset.load(args.manifest, args.clips, args.split)
    options = [] if "parakeet" in args.binary.name else GREEDY
    parts = args.out.with_suffix(".parts")
    links = link_clips(clips, parts)
    # A run that was stopped carries on where it left off.
    todo = [str(link) for link in links.values() if not text_file(link).exists()]
    peaks = parts / "peak-kib"
    began = time.time()
    if todo:
        peak = peak_kib([str(args.binary), "-m", str(args.model), "-t", str(args.threads), "-ng", "-np", "-otxt",
                         *options, *todo])
        peaks.write_text(f"{max(peak, int(peaks.read_text()) if peaks.exists() else 0)}\n")
    peak = int(peaks.read_text())
    clipset.save(args.out, {clip: read(link) for clip, link in links.items()}, {
        "runtime": f"whisper.cpp {args.binary.name}",
        "options": options,
        "weight_bytes": args.model.stat().st_size,
        "peak_rss_mb": round(peak / 1024),
        "wall_seconds": round(time.time() - began),
        "clips": len(clips),
    })
    print(f"{args.out.stem}: {len(clips)} clips, peak {peak / 1024:.0f} MB")


if __name__ == "__main__":
    main()
