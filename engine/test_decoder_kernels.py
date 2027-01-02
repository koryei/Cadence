#!/usr/bin/env python3
"""Checks on an ordinary x86-64 computer, without Metal, that the queued decoder steps agree with the CPU.

It takes the real kernels out of the patched engine source, compiles them as C++ and runs every GPU
thread of them on the CPU. Then it decodes made-up windows twice and compares every bit:

- the old way: the CPU reads each token, works out what may come next, and writes the next step's inputs
- the new way: the GPU chooses the token and `advance` in ops.metal prepares the next step itself

`advance` keeps the state of the timestamp rules in the decoder, so this is where a wrong rule would
show: the token, its probability, `no_speech`, and the inputs of every step must be identical.

This proves the logic. It cannot prove speed, or how Metal compiles and schedules the kernels.

  engine/build.sh --check --blood PATH
  python3 engine/test_decoder_kernels.py [--windows N] [--source vendor/whisper.blood-patched]
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def between(text, start, end):
    """From the line that begins with `start` to the first later line that is exactly `end`."""
    match = re.search(rf"^{re.escape(start)}.*?^{re.escape(end)}$", text, re.M | re.S)
    if not match:
        sys.exit(f"error: '{start}' was not found. Is this the patched engine source?")
    return match.group(0)


def kernels(source):
    folder = Path(source) / "src/kernels"
    common, ops = ((folder / f"{n}.metal").read_text() for n in ("common", "ops"))
    parts = re.findall(r"^struct \w+ +\{.*\};$", common, re.M)
    parts += [re.search(r"^static inline bool better.*$", ops, re.M).group(0),
              between(ops, "static inline void best_of", "}"),
              between(ops, "static inline float sum_of", "}"),
              between(ops, "kernel void pick", "}"),
              between(ops, "kernel void advance", "}")]
    code = re.sub(r"\[\[[^\]]*\]\]", "", "\n".join(parts))
    # Arrays that a threadgroup shares become variables that all its threads share.
    return re.sub(r"^(\s+)threadgroup (\w+ \w+\[\d+\];)", r"\1static \2", code, flags=re.M)


# The list of blocked tokens in token_rules.blood, and how the C++ side is told which layout to use.
LAYOUTS = {"English models": ("SUPPRESS", []), "large-v3-turbo": ("SUPPRESS_LARGE_V3", ["-DLARGE_V3"])}


def suppressed(source, name):
    """The tokens the engine always blocks, from its own list."""
    rules = (Path(source) / "src/token_rules.blood").read_text()
    return re.search(rf"{name}: \[u32; \d+\] = \[(.*?)\]", rules, re.S).group(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--source", default=ROOT / "vendor/whisper.blood-patched")
    parser.add_argument("--windows", type=int, default=18, help="made-up windows to decode (default 18)")
    parser.add_argument("--jobs", type=int, default=min(6, os.cpu_count() or 1))
    options = parser.parse_args()
    for layout, (name, flags) in LAYOUTS.items():
        print(f"-- {layout}")
        check(options, name, flags)
    print("Every token, probability and rule was identical, bit for bit.")


def check(options, name, flags):
    """Decodes the made-up windows both ways for one layout, and stops the program if they differ."""
    with tempfile.TemporaryDirectory() as folder:
        Path(folder, "kernels.inc").write_text(kernels(options.source))
        Path(folder, "suppressed.inc").write_text(suppressed(options.source, name))
        program = Path(folder, "test")
        subprocess.run(["c++", "-std=c++20", "-O2", "-march=native", "-w", *flags, f"-I{folder}", "-o", program,
                        ROOT / "engine/test_decoder_kernels.cpp"], check=True)

        def run(job):
            return subprocess.run([program, str(job), str(options.windows), str(options.jobs)], capture_output=True, text=True)
        with ThreadPoolExecutor(options.jobs) as pool:
            results = list(pool.map(run, range(options.jobs)))
    totals = {}
    for result in results:
        if result.returncode:
            sys.exit(f"FAILED: {result.stderr.strip() or result.returncode}")
        for name, value in re.findall(r"(.+): (\d+)\n", result.stdout):
            totals[name] = totals.get(name, 0) + int(value)
    for name, value in totals.items():
        print(f"{name}: {value}")
    missing = [name for name, value in totals.items() if not value]
    if missing:
        sys.exit(f"FAILED: these cases never came up, so they were not tested: {', '.join(missing)}")

if __name__ == "__main__":
    main()
