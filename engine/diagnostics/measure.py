#!/usr/bin/env python3
"""Runs the diagnostic engine over a folder of clips and prints one table per clip length.

It needs a Mac with Apple silicon and the engine from `engine/build.sh --diagnostics`. Clips are
WAV files, 16-bit, mono, 16 kHz. README.md in this folder explains every number.

  python3 engine/diagnostics/measure.py build/engine/whisper_blood_diagnostics MODEL.bin CLIPS
  python3 engine/diagnostics/measure.py ENGINE MODEL.bin CLIPS --mode detailed
  python3 engine/diagnostics/measure.py ENGINE MODEL.bin CLIPS --overhead --shipped build/engine/whisper_blood
"""
import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time
import wave
from collections import defaultdict
from pathlib import Path

TIMEOUT = 60  # seconds; only a hang takes this long
WINDOW_FRAMES = 3000  # the engine always encodes 30 seconds, in frames of 10 ms
CLOCK_SLACK = 50_000  # ns by which two clock readings may disagree before we warn
STORAGE = {0: "shared", 1: "managed", 2: "private", 3: "memoryless"}
MB = 1024 * 1024


def seconds(path):
    with wave.open(str(path)) as clip:
        if (clip.getframerate(), clip.getnchannels(), clip.getsampwidth()) != (16000, 1, 2):
            sys.exit(f"error: {path} is not 16-bit, mono, 16 kHz")
        return clip.getnframes() / 16000


class Engine:
    """One session. `mode` None runs an engine without the probe, such as the shipped one.
    `arguments` go after the model, such as `--trim-ms 500`."""

    def __init__(self, program, model, mode, folder, arguments=()):
        self.reports = None
        environment = {k: v for k, v in os.environ.items() if not k.startswith("WB_PROBE")}
        if mode:
            environment["WB_PROBE"] = mode
        if mode in ("coarse", "detailed"):
            handle, path = tempfile.mkstemp(suffix=".jsonl", dir=folder)
            os.close(handle)
            environment["WB_PROBE_OUT"] = path
            self.reports = open(path, encoding="utf-8")
        self.process = subprocess.Popen([program, "session", model, *arguments], env=environment,
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.number = 0
        self.expect("ready")
        self.startup = self.report()

    def expect(self, event):
        line = self.process.stdout.readline()
        answer = json.loads(line) if line else {"event": "the engine stopped"}
        if answer["event"] != event:
            sys.exit(f"error: expected '{event}' from the engine, got {answer}")
        return answer

    def report(self):
        """The next report. The engine writes it just after its answer, so it may need a moment."""
        if not self.reports:
            return None
        line, deadline = "", time.monotonic() + TIMEOUT
        while not line.endswith("\n"):
            if time.monotonic() > deadline:
                sys.exit("error: no report arrived. Was this engine built with --diagnostics?")
            part = self.reports.readline()
            line += part
            if not part:
                time.sleep(0.001)
        return json.loads(line)

    def ask(self, clip):
        """Sends one clip. Returns the answer, the milliseconds until it arrived, and the report."""
        self.number += 1
        began = time.perf_counter()
        self.process.stdin.write(f"transcribe {self.number} {clip}\n".encode())
        self.process.stdin.flush()
        answer = self.expect("result")
        return answer, (time.perf_counter() - began) * 1000, self.report()

    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=TIMEOUT)
        self.process.stdout.close()
        if self.reports:
            self.reports.close()


# From a report to numbers. Every time in a report is in nanoseconds of one clock.

def ms(began, ended):
    return (ended - began) / 1e6


def problems(report):
    """Reasons not to trust a report."""
    found = []
    if report["dropped"]:
        found.append(f"{report['dropped']} events were dropped")
    if report["mode"] == "detailed" and not report["gpu_stages"]:
        found.append("this GPU does not offer timestamps per stage")
    for number, command in enumerate(report["commands"]):
        if command["gpu_start"] + CLOCK_SLACK < command["began"] or command["gpu_end"] > command["wait_ended"] + CLOCK_SLACK:
            found.append(f"the GPU times of '{command['name']}' lie outside its CPU times")
        parts = [s for s in report["stages"] if s["commands"] == number]
        whole = command["gpu_end"] - command["gpu_start"]
        if any(not s["gpu_end"] for s in parts):
            found.append(f"a GPU stage of '{command['name']}' has no time")
        elif parts and not 0.8 * whole <= sum(s["gpu_end"] - s["gpu_start"] for s in parts) <= 1.1 * whole:
            found.append(f"the stages of '{command['name']}' do not add up to its GPU time")
    return found


def step_numbers(report):
    """{step: [milliseconds, times it ran, footprint in MB, Metal memory in MB]}, in order."""
    rows = {}
    for step in report["steps"]:
        row = rows.setdefault(step["name"], [0.0, 0, None, None])
        row[0] += ms(step["began"], step["ended"])
        row[1] += 1
        if step["footprint"] is not None:
            row[2:] = [step["footprint"] / MB, step["allocated"] / MB]
    return rows


def command_numbers(report):
    """{kind of command buffer: how the CPU and GPU spent its time}, summed over the report."""
    rows = {}
    for c in report["commands"]:
        row = rows.setdefault(c["name"], defaultdict(int))
        row["count"] += 1
        row["cpu encodes"] += ms(c["began"], c["encoded"])
        row["commit"] += ms(c["encoded"], c["committed"])
        row["kernel schedules"] += ms(c["kernel_start"], c["kernel_end"])
        row["until gpu starts"] += ms(c["committed"], c["gpu_start"])
        row["gpu runs"] += ms(c["gpu_start"], c["gpu_end"])
        row["until cpu wakes"] += ms(c["gpu_end"], c["wait_ended"])
        row["cpu waits"] += ms(c["wait_began"], c["wait_ended"])
        for key in ("encoders", "dispatches", "barriers"):
            row[key] += c[key]
    return rows


def stage_numbers(report):
    """{(kind of command buffer, stage): GPU milliseconds}, summed over the report."""
    rows = {}
    for s in report["stages"]:
        numbered = s["name"] in ("block", "layer")
        key = (report["commands"][s["commands"]]["name"], f"{s['name']} {s['index']}" if numbered else s["name"])
        rows[key] = rows.get(key, 0.0) + ms(s["gpu_start"], s["gpu_end"])
    return rows


def request_numbers(report):
    steps = [s for s in report["steps"] if s["name"] != "wait for request"]
    total = ms(steps[0]["began"], steps[-1]["ended"])
    gpu = sum(ms(c["gpu_start"], c["gpu_end"]) for c in report["commands"])
    decoder = [c for c in report["commands"] if c["name"] == "decoder step"]
    return {
        "total ms": total,
        "GPU busy ms": gpu,
        "GPU idle ms": total - gpu,
        "command buffers and waits": len(report["commands"]),
        "encoders": sum(c["encoders"] for c in report["commands"]),
        "dispatches": sum(c["dispatches"] for c in report["commands"]),
        "real frames": sum(w["n_frames"] for w in report["windows"]),
        "encoded frames": report.get("answer", {}).get("encoded_ms", WINDOW_FRAMES * len(report["windows"]) * 10) // 10,
        "windows": len(report["windows"]),
        "tokens": sum(w["tokens"] for w in report["windows"]),
        "decoder steps": len(decoder),
        "windows at the token limit": sum(w["hit_limit"] for w in report["windows"]),
        "peak footprint MB": report["peak_footprint"] / MB,
    }


# Tables

def median(values):
    """The middle value. Counts stay whole numbers when they can."""
    values = [v for v in values if v is not None]
    if not values:
        return None
    middle = statistics.median(values)
    return int(middle) if all(isinstance(v, int) for v in values) and middle == int(middle) else middle


def table(headings, rows):
    def cell(value):
        return "" if value is None else f"{value:.3f}" if isinstance(value, float) else str(value)
    lines = [headings, ["---"] + ["---:"] * (len(headings) - 1)] + [[cell(v) for v in row] for row in rows]
    print("\n".join("| " + " | ".join(line) + " |" for line in lines) + "\n")


def merged(dictionaries):
    """{key: every value it had}, keeping the order in which keys first appear."""
    out = {}
    for d in dictionaries:
        for key, value in d.items():
            out.setdefault(key, []).append(value)
    return out


def print_steps(reports):
    rows = []
    for name, values in merged(map(step_numbers, reports)).items():
        rows.append([name] + [median(column) for column in zip(*values)])
    table(["CPU step", "ms", "times", "footprint MB after", "Metal MB after"], rows)


def print_commands(reports):
    keys = ["count", "cpu encodes", "commit", "kernel schedules", "until gpu starts", "gpu runs", "until cpu wakes",
            "cpu waits", "encoders", "dispatches", "barriers"]
    rows = []
    for name, values in merged(map(command_numbers, reports)).items():
        rows.append([name] + [median(v[key] for v in values) for key in keys])
    table(["Command buffers (ms, summed)"] + keys, rows)


def print_stages(reports):
    if any(r["stages"] for r in reports):
        rows = [[f"{kind}: {stage}", median(values)] for (kind, stage), values in merged(map(stage_numbers, reports)).items()]
        table(["GPU stage", "ms, summed"], rows)


def print_startup(reports):
    first = reports[0]
    print(f"## Start-up, {len(reports)} starts\n")
    begin = first["steps"][0]["began"]
    print(f"Process start to loaded: {median(ms(r['steps'][0]['began'], r['loaded']) for r in reports):.3f} ms, "
          f"to ready: {median(ms(r['steps'][0]['began'], r['steps'][-1]['ended']) for r in reports):.3f} ms\n")
    print_steps(reports)
    print_commands(reports)
    print_stages(reports)
    # The same pipeline may be made more than once, so rows are told apart by their order.
    rows = []
    for number, p in enumerate(first["pipelines"]):
        times = [ms(r["pipelines"][number]["began"], r["pipelines"][number]["ended"]) for r in reports]
        rows.append([f"{number + 1}. {p['name']}", p["bias"], p["gelu"], median(times)])
    table(["Pipeline", "bias", "gelu", "ms"], rows)
    rows = [[b["name"], b["bytes"] / MB, b["allocated"] / MB, STORAGE.get(b["storage"], b["storage"]), ms(b["began"], b["made"]),
             ms(begin, b["made"]), ms(begin, b["freed"]) if b["freed"] else "alive"] for b in first["buffers"]]
    print("Buffers of the first start. Times count from the start of the process.\n")
    table(["Buffer", "MB", "allocated MB", "storage", "ms to make", "made at ms", "freed at ms"], rows)


def print_requests(length, runs):
    reports = [report for _, report in runs]
    lengths = [duration for duration, _ in runs]
    print(f"## Clips of about {length:g} s: {len(set(lengths))} lengths from {min(lengths):.2f} to {max(lengths):.2f} s, {len(runs)} requests\n")
    print("Middle values over all requests.\n")
    table(["Request", "middle", "lowest", "highest"],
          [[name, median(values), min(values), max(values)] for name, values in merged(map(request_numbers, reports)).items()])
    print_steps(reports)
    print_commands(reports)
    print_stages(reports)
    rows = [[b["name"], b["bytes"] / MB, STORAGE.get(b["storage"], b["storage"]), ms(b["began"], b["made"]),
             ms(b["made"], b["freed"]) if b["freed"] else "alive"] for b in reports[-1]["buffers"]]
    print("Buffers made or freed by the last request.\n")
    table(["Buffer", "MB", "storage", "ms to make", "ms it lived"], rows)


def measure(options, clips, folder):
    startups, runs, raw = [], defaultdict(list), []
    for start in range(options.starts):
        engine = Engine(options.engine, options.model, options.mode, folder)
        startups.append(engine.startup)
        if start == 0:
            for _ in range(options.rounds):
                for clip, duration in clips:
                    time.sleep(options.pause)
                    answer, _, report = engine.ask(clip)
                    report["clip"] = clip.name
                    report["answer"] = answer
                    raw.append(report)
                    runs[min(options.lengths, key=lambda n: abs(n - duration))].append((duration, report))
        engine.close()

    options.raw.parent.mkdir(parents=True, exist_ok=True)
    options.raw.write_text("".join(json.dumps(r) + "\n" for r in startups + raw), encoding="utf-8")
    machine = startups[0]
    states = sorted({r["thermal_state"] for r in startups + raw})
    print(f"# Engine measurements, {options.mode}\n\n{machine['mac']}, {machine['gpu']}, macOS {machine['macos']}, model {Path(options.model).name}, "
          f"low power mode {'on' if machine['low_power'] else 'off'}, thermal states {states} (0 is cool). Raw reports: {options.raw}\n")
    warnings = sorted({p for r in startups + raw for p in problems(r)})
    for warning in warnings:
        print(f"**Warning:** {warning}\n")
    print_startup(startups)
    for length in sorted(runs):
        print_requests(length, runs[length])


def overhead(options, clips, folder):
    """Takes turns between engines, so that heat and other programs affect all of them alike."""
    engines = {mode: Engine(options.engine, options.model, mode, folder) for mode in ("off", "coarse", "detailed")}
    if options.shipped:
        engines["shipped"] = Engine(options.shipped, options.model, None, folder)
    names = list(engines)
    for name in names:
        engines[name].ask(clips[0][0])  # not counted
    ratios, different, turn = defaultdict(list), defaultdict(int), 0
    for _ in range(options.rounds):
        for clip, _ in clips:
            order = names[turn % len(names):] + names[:turn % len(names)]
            turn += 1
            results = {}
            for name in order:
                time.sleep(options.pause)
                results[name] = engines[name].ask(clip)[:2]
            for name in names[1:]:
                ratios[name].append((results[name][1] / results["off"][1] - 1) * 100)
                different[name] += results[name][0]["text"] != results["off"][0]["text"]
    for engine in engines.values():
        engine.close()
    print(f"# Time added, against the same engine with the probe off ({turn} comparisons each)\n")
    rows = []
    for name in names[1:]:
        low, middle, high = statistics.quantiles(ratios[name], n=4)
        rows.append([name, middle, low, high, different[name]])
    table(["Engine", "middle %", "lower quarter %", "upper quarter %", "answers with other text"], rows)


def compare(options, clips, folder):
    """Runs every clip through the whole window and through a trimmed one, and checks the text.

    Nothing here needs the probe: both are ordinary sessions, the second started with
    `--trim-ms`. The table says how much audio each engine encoded and how long each took, and the
    script exits with 1 if one clip came back with different text. That is the result a shorter
    window cannot have, because a changed answer can be a sentence nobody said.
    """
    engines = {"whole": Engine(options.engine, options.model, None, folder),
               "trim": Engine(options.engine, options.model, None, folder, ["--trim-ms", str(options.trim_ms)])}
    rows, differing, turn = defaultdict(list), [], 0
    for _ in range(options.rounds):
        for clip, duration in clips:
            # Taking turns keeps heat and other programs off one side.
            names = ["whole", "trim"] if turn % 2 == 0 else ["trim", "whole"]
            turn += 1
            got = {}
            for name in names:
                time.sleep(options.pause)
                answer, elapsed, _ = engines[name].ask(clip)
                got[name] = (answer, elapsed)
            before, after = got["whole"], got["trim"]
            same = before[0]["text"] == after[0]["text"]
            if not same:
                differing.append((clip.name, duration, before[0]["text"], after[0]["text"]))
            rows[min(options.lengths, key=lambda n: abs(n - duration))].append({
                "same": same,
                "before_ms": before[1], "after_ms": after[1],
                "before_encode": before[0].get("encode_ms", 0.0), "after_encode": after[0].get("encode_ms", 0.0),
                "before_audio": before[0].get("encoded_ms", 0) / 1000, "after_audio": after[0].get("encoded_ms", 0) / 1000,
            })
    for engine in engines.values():
        engine.close()
    total = sum(len(v) for v in rows.values())
    same = sum(1 for v in rows.values() for row in v if row["same"])
    print(f"# A window of the audio, against the whole 30 seconds\n")
    print(f"Engine: {options.engine}, model {Path(options.model).name}, {total} clips, "
          f"{options.trim_ms} ms of silence kept after the audio, low power mode not checked here.\n")
    table(["Clips of", "Clips", "Same text", "Before ms", "After ms", "Saved ms", "Before encode ms", "After encode ms",
           "Before encoded s", "After encoded s"],
          [[f"{length:g} s", len(v), sum(1 for row in v if row["same"]),
            median([row["before_ms"] for row in v]), median([row["after_ms"] for row in v]),
            median([row["before_ms"] - row["after_ms"] for row in v]),
            median([row["before_encode"] for row in v]), median([row["after_encode"] for row in v]),
            median([row["before_audio"] for row in v]), median([row["after_audio"] for row in v])]
           for length, v in sorted(rows.items())])
    print(f"Text came back identical for {same} of {total} clips.\n")
    for name, duration, before_text, after_text in differing[:20]:
        print(f"- {name} ({duration:.2f} s)\n  whole:  {before_text}\n  trimmed: {after_text}")
    if differing:
        print(f"**{len(differing)} of {total} clips changed text.** A shorter window cannot ship while this "
              f"is not 0: the changed answer may be a repeat or a sentence nobody said.\n")
        sys.exit(1)
    print("Every clip kept its text, which is what a shorter window needs before it can ship.\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("engine", type=lambda p: str(Path(p).resolve()))
    parser.add_argument("model", type=lambda p: str(Path(p).resolve()))
    parser.add_argument("clips", type=lambda p: Path(p).resolve(), help="a folder of WAV files")
    parser.add_argument("--mode", choices=("coarse", "detailed"), default="coarse")
    parser.add_argument("--rounds", type=int, default=3, help="times each clip is sent (default 3)")
    parser.add_argument("--starts", type=int, default=5, help="engine starts to measure (default 5)")
    parser.add_argument("--pause", type=float, default=0.0, help="idle seconds before each clip (default 0)")
    parser.add_argument("--lengths", type=lambda s: [float(n) for n in s.split(",")], default=[1.5, 5, 10, 15, 20],
                        help="one table each; a clip counts for the nearest (default 1.5,5,10,15,20)")
    parser.add_argument("--raw", type=Path, help="where to keep the raw reports (default build/diagnostics/)")
    parser.add_argument("--overhead", action="store_true", help="only compare the time with the probe off, coarse and detailed")
    parser.add_argument("--shipped", type=lambda p: str(Path(p).resolve()), help="with --overhead: also compare this engine")
    parser.add_argument("--compare", action="store_true", help="compare the whole window against a trimmed one, and check the text")
    parser.add_argument("--trim-ms", type=int, default=500, help="with --compare: the silence the trimmed window keeps after the audio (default 500)")
    options = parser.parse_args()
    if options.rounds < 1 or options.starts < 1:
        parser.error("--rounds and --starts must be at least 1")
    clips = [(path, seconds(path)) for path in sorted(options.clips.glob("*.wav"))]
    if not clips:
        parser.error(f"there are no WAV files in {options.clips}")
    if options.overhead and options.rounds * len(clips) < 2:
        parser.error("--overhead needs at least two comparisons: add clips or rounds")
    if options.compare and options.overhead:
        parser.error("--compare and --overhead do different jobs: run them separately")
    if not 0 <= options.trim_ms < 30000:
        parser.error("--trim-ms must be from 0 up to 29999")
    if not options.raw:
        root = Path(__file__).resolve().parents[2]
        options.raw = root / "build/diagnostics" / f"{time.strftime('%Y%m%d-%H%M%S')}-{options.mode}.jsonl"
    with tempfile.TemporaryDirectory() as folder:
        if options.compare:
            compare(options, clips, folder)
        else:
            (overhead if options.overhead else measure)(options, clips, folder)


if __name__ == "__main__":
    main()
