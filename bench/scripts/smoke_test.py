#!/usr/bin/env python3
"""Runs all of PerfBench against a pretend engine and checks the results.

    smoke_test.py FOLDER_WITH_PERFBENCH [--insert ROUTE]

It proves that the tool itself works: that it times, counts, compares and
notices a worse engine. It needs no speech, no model and no GPU, so it runs on
build servers. The figures it prints say nothing about Cadence.

The same file is also the pretend engine. It knows each clip by its first
tenth of a second and answers with that clip's transcript. A copy whose name
contains "worse" is slower, bigger and leaves out the last word of some clips.
"""
import array
import hashlib
import json
import math
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import wave

RATE = 16_000
START = RATE // 10
WORDS = ("amber basket cedar dragon engine forest garden harbor island jacket kitten ladder "
         "marble needle orange pepper quartz ribbon silver timber").split()


# --- The pretend engine -----------------------------------------------------

def start_of(path):
    """The first tenth of a second. Skips the header, whose length may differ."""
    return hashlib.sha256(pathlib.Path(path).read_bytes()[44:44 + START * 2]).hexdigest()


def pretend_engine():
    is_worse = "worse" in pathlib.Path(__file__).name
    known = json.loads(pathlib.Path(os.environ["PRETEND_ENGINE_CLIPS"]).read_text())
    memory = bytearray(os.urandom(1 << 20) * (120 if is_worse else 60))
    time.sleep(0.1)
    print('{"event":"ready"}', flush=True)
    for line in sys.stdin:
        if line.split()[0] in ("warm", "abandon"):
            continue  # These have no answer.
        _, number, path = line.rstrip("\n").split(" ", 2)
        words = known[start_of(path)].split()
        time.sleep(0.15 if is_worse else 0.05)
        if is_worse and len(words[0]) == 6 and words[0][0] in "abcdefghij":
            words = words[:-1]
        print(json.dumps({"event": "result", "id": int(number), "text": " ".join(words), "no_speech": 0.01,
                          "hit_limit": False}), flush=True)
    del memory


# --- Made-up clips ----------------------------------------------------------

def made_up_sound(number, seconds):
    """Tones with short gaps, different for every clip."""
    samples = array.array("h")
    for index in range(int(seconds * RATE)):
        is_loud = index % RATE < RATE * 0.8
        hiss = (index * 7919 + number) % 13 - 6
        samples.append(int(hiss + (6000 * math.sin(index * (0.1 + number * 0.003)) if is_loud else 0)))
    return samples


def write_clips(folder):
    """Clips and manifests with the same layout as the real ones, but shorter."""
    known = {}

    def write(number, name, seconds, folders):
        words = " ".join(WORDS[(number * step + step) % len(WORDS)] for step in (1, 3, 7, 9)).upper()
        samples = made_up_sound(number, seconds).tobytes()
        for part in folders:
            path = folder / "clips" / part / f"{name}.wav"
            path.parent.mkdir(parents=True, exist_ok=True)
            with wave.open(str(path), "wb") as target:
                target.setparams((1, 2, RATE, 0, "NONE", ""))
                target.writeframes(samples)
        known[start_of(path)] = words.lower()
        return {"id": name, "speaker": str(number), "duration_seconds": seconds, "transcript": words}

    speed = []
    for number in range(9):
        target = [1.5, 5, 15, 20][max(0, number - 5)]
        clip = write(number, f"speed-{number}", 0.6 if target == 1.5 else 1.2, ["speed"])
        speed.append({**clip, "target_seconds": target, "wav_sha256": ""})
    accuracy = [{**write(100 + number, f"accuracy-{number}", 1.0, ["clean", "noise5"]),
                 "split": ("tune", "held-out")[number % 2]} for number in range(14)]
    paused = [{**write(200 + number, f"paused-{number}", 1.5, ["paused"]),
               "split": ("tune", "held-out")[number % 2]} for number in range(6)]
    (folder / "paused.json").write_text(json.dumps({"clips": paused}))
    (folder / "speed.json").write_text(json.dumps({"clips": speed}))
    (folder / "accuracy.json").write_text(json.dumps({"clips": accuracy}))
    (folder / "known.json").write_text(json.dumps(known))


# --- The test ---------------------------------------------------------------

def check(condition, message):
    if not condition:
        sys.exit(f"error: {message}")


def check_results(results, route):
    check(results.get("stoppedEarly") is None, f"stopped early: {results.get('stoppedEarly')}")
    timed = [run for run in results["speed"] if run["kind"] == "speed"]
    failed = [run["trace"].get("problem") for run in results["speed"] if "releaseToVisible" not in run["stages"]]
    check(timed and not failed, f"dictations without visible text: {failed}")
    check({run["kind"] for run in results["speed"]} == {"warmUp", "speed", "cold"}, "a kind of run is missing")
    for run in timed:
        missing = {"pressToMicrophoneCode", "pressToEngineProcess", "pressToEngineReady", "releaseToAudioWritten",
                   "transcribe", "cleanUp", "save", "insert", "engineFinishedToVisible"} - run["stages"].keys()
        check(not missing, f"stages without a time: {missing}")
        check(run["score"]["errors"]["edits"] == 0 or run["side"] == "B", "side A heard the wrong words")
        memory = run["memory"]
        check(memory["peakMB"] > memory["averageMB"] > memory["idleMB"] > 0, f"memory makes no sense: {memory}")
        check(memory["engineLifetimeMaxMB"] > (110 if run["side"] == "B" else 50), f"engine not measured: {memory}")

    bursts = {(run["side"], run["gapMs"]): run["check"] for run in results["bursts"]}
    check(all(not found["mixedUp"] for found in bursts.values()), "bursts were mixed up")
    check(all(not found["dropped"] for found in bursts.values()), f"bursts were dropped: {bursts}")
    check(results["readInPlace"] == {"A": True, "B": True}, "the models were not prepared")

    for table in results["accuracyTables"]:
        comparison = table["comparison"]
        check(table["sides"]["A"]["edits"] == 0, "side A should make no errors")
        check(table["sides"]["B"]["lastWordsMissing"] == comparison["worse"] > 0 == comparison["better"],
              f"the worse engine was not found out: {table}")
    if sys.platform == "darwin":
        check(all(run["times"] for run in results["resampling"]), "resampling was not timed")
    print(f"PerfBench works, with text going to: {route}")


def main():
    programs = pathlib.Path(sys.argv[1]).resolve()
    route = sys.argv[3] if len(sys.argv) == 4 else "own"
    with tempfile.TemporaryDirectory() as name:
        folder = pathlib.Path(name)
        write_clips(folder)
        for engine in ("good", "worse"):
            (folder / engine).write_text(pathlib.Path(__file__).read_text())
            (folder / engine).chmod(0o755)
        subprocess.run(
            [programs / "PerfBench", "full", "--engine", f"A={folder / 'good'}", "--engine", f"B={folder / 'worse'}",
             "--model", folder / "known.json", "--manifests", folder, "--clips", folder / "clips", "--rounds", "1",
             "--cold", "1", "--settle", "0.1", "--gaps", "0,1000", "--sets", "clean,noise5", "--insert", route, "--output", folder / "out"],
            check=True, env={**os.environ, "PRETEND_ENGINE_CLIPS": str(folder / "known.json")})
        check_results(json.loads((folder / "out.json").read_text()), route)


if __name__ == "__main__":
    if sys.argv[1:2] == ["session"]:
        pretend_engine()
    elif sys.argv[1:2] == ["prepare"]:
        pathlib.Path(sys.argv[3]).write_text("prepared")
    elif len(sys.argv) in (2, 4):
        main()
    else:
        sys.exit(__doc__)
