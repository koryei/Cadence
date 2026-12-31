#!/usr/bin/env python3
"""Does a little GPU work while a person speaks make the answer come sooner?

  python3 engine/diagnostics/warm.py build/engine/whisper_blood MODEL.bin CLIP.wav [CLIP.wav ...]

Between key press and release the GPU has nothing to do, so it clocks down. Here every request
comes after a rest, as in a dictation. The rest is either left empty or filled with small `warm`
requests. Every pattern hears every clip, in turns. The default run takes about a minute.
"""
import argparse
import statistics
import tempfile
import time

from measure import Engine

# (how often in milliseconds, how much work each time). None leaves the GPU alone.
PATTERNS = {"rest": None, "1 every 500 ms": (500, 1), "1 every 100 ms": (100, 1),
            "5 every 100 ms": (100, 5), "20 every 100 ms": (100, 20)}


def rest(engine, seconds, pattern):
    """Waits as long as a person speaks, and sends the pattern's `warm` requests meanwhile."""
    end = time.monotonic() + seconds
    while (left := end - time.monotonic()) > 0:
        if pattern is None:
            time.sleep(left)
            continue
        every, count = pattern
        engine.process.stdin.write(f"warm {count}\n".encode())
        engine.process.stdin.flush()
        time.sleep(min(every / 1000, max(0, end - time.monotonic())))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("engine")
    parser.add_argument("model")
    parser.add_argument("clips", nargs="+")
    parser.add_argument("--rounds", type=int, default=4, help="requests per pattern (default 4)")
    parser.add_argument("--rest", type=float, default=3, help="seconds of rest before each request (default 3)")
    options = parser.parse_args()
    if options.rounds < 1 or options.rest <= 0:
        parser.error("--rounds and --rest must be above 0")

    names = list(PATTERNS)
    runs = {name: [] for name in names}
    with tempfile.TemporaryDirectory() as folder:
        engine = Engine(options.engine, options.model, None, folder)
        engine.ask(options.clips[0])
        for number in range(options.rounds):
            clip = options.clips[number % len(options.clips)]
            # A different pattern starts each round, so none of them always gets the cooler Mac.
            for step in range(len(names)):
                name = names[(number + step) % len(names)]
                rest(engine, options.rest, PATTERNS[name])
                answer, elapsed, _ = engine.ask(clip)
                runs[name].append((elapsed, answer["encode_ms"], answer["text"]))
        engine.close()

    print("| While speaking | median ms | slowest ms | encoder median ms | saved, median ms | same text |")
    print("|---|---:|---:|---:|---:|---:|")
    for name in names:
        times = [run[0] for run in runs[name]]
        saved = [alone[0] - run[0] for alone, run in zip(runs["rest"], runs[name])]
        same = sum(alone[2] == run[2] for alone, run in zip(runs["rest"], runs[name]))
        print(f"| {name} | {statistics.median(times):.1f} | {max(times):.1f} | "
              f"{statistics.median(run[1] for run in runs[name]):.1f} | {statistics.median(saved):.1f} | "
              f"{same} of {len(times)} |")


if __name__ == "__main__":
    main()
