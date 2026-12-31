#!/usr/bin/env python3
"""Works through the 10WH measurements on the owner's Mac while nobody uses it.

  caffeinate -s python3 bench/10wh/overnight.py BLOCK ENGINES OUTPUT --until "2026-12-31 09:00"

Waits until the Mac has been left alone for fifteen minutes on mains power, then does one step at a
time. If somebody comes back, the step is stopped at once, so that the Mac is theirs again, and
repeated later. Builds and downloads do not wait for that: they run at any time on mains power, on
two cores and at the lowest priority, which the owner allowed on 2026-12-30. Finished steps are remembered in OUTPUT/done, so the same command carries on.

Ends with 0 when the block is finished, 10 to be started again (it never runs for more than about
two hours), and 11 when the time given with --until has come.
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# Another Mac may keep its checkout elsewhere.
MAIN_CHECKOUT = Path(os.environ.get("CADENCE_CHECKOUT", "/Users/aarav/Developer/Cadence"))
BLOOD = MAIN_CHECKOUT / "vendor/blood-0.0.22/blood"
COMMITS = {"main": "5990b94", "memory": "dbe2632b7d9c66a318d670e1c1dc2aab28ea2573",
           "queue": "eaa97e997fffdec3125e879f30bf8c26612399e9", "trim": "adbe4ffef87e8bce0b950ae5c169749b87565ab5",
           "stack": "HEAD",
           # #21, #24 and #43 as they are to be merged, with their engine patches rebuilt.
           "landing": "7d43217227a7549936e97635210d720e86526eaa"}
BASE, SMALL = "models/ggml-base.en.bin", "models/ggml-small.en.bin"
IDLE_BEFORE_START = 900  # seconds; the owner may pause for a few minutes while trying the app
BACK = 15  # less idle time than this during a step means that somebody is here
# Steps that may run while the owner works. Everything else keeps the GPU busy or measures time.
LIGHT = ("build", "clips", "tool", "models")
LAST_START = 60 * 60  # no step starts later than this, so that the longest still fits in two hours


def output_of(*command):
    return subprocess.run(command, capture_output=True, text=True).stdout


def idle_seconds():
    for line in output_of("ioreg", "-r", "-d", "1", "-k", "HIDIdleTime").splitlines():
        if '"HIDIdleTime"' in line:
            return int(line.split("=")[1]) / 1e9
    return 0  # unknown counts as in use


def on_mains():
    return "AC Power" in output_of("pmset", "-g", "batt")


def dictating():
    return bool(output_of("pgrep", "-f", "whisper_blood.* session "))


def clips(group, count):
    """The first clips of about `group` seconds."""
    listed = json.loads((ROOT / "bench/clips/speed.json").read_text())["clips"]
    names = [clip["id"] for clip in listed if clip["target_seconds"] == group]
    return [str(ROOT / f"vendor/perf-clips/speed/{name}.wav") for name in names[:count]]


def build(name, engines):
    """Builds one engine in its own worktree and keeps only the program."""
    source = engines / f"src-{name}"
    script = f"""
      set -euo pipefail
      [ -d "{source}" ] || git -C "{ROOT}" worktree add --detach "{source}" {COMMITS[name]}
      mkdir -p "{source}/vendor"
      [ -d "{source}/vendor/whisper.blood" ] || [ ! -d "{MAIN_CHECKOUT}/vendor/whisper.blood" ] || cp -R "{MAIN_CHECKOUT}/vendor/whisper.blood" "{source}/vendor/"
      cd "{source}" && BLOOD_DAEMON=0 BLOOD_JOBS=2 engine/build.sh --blood "{BLOOD}"
      cp build/engine/whisper_blood "{engines}/{name}" && shasum -a 256 "{engines}/{name}" """
    return ["bash", "-c", script]


def steps(block, engines, results):
    """(name, command) in order. Block 1 also prepares everything."""
    run = lambda name, *part: ("-".join([name, *part]), ["bench/10wh/run.sh", name, str(engines), str(results), *part])
    test = lambda name, source: (f"session-{name}", [
        "python3", str(engines / f"src-{source}/engine/test_session.py"), str(engines / name), BASE, *clips(5.0, 2)])
    # In halves, so that an interruption costs ten minutes and not half an hour.
    halves = lambda *names: [run(name, part) for name in names for part in ("speed", "accuracy")]
    if block == 1:
        names = [name for name in COMMITS if name != "landing"]
        return ([(f"build-{name}", build(name, engines)) for name in names]
                + [("clips", ["bench/scripts/setup_perf.sh"]),
                   ("tool", ["swift", "build", "--package-path", "bench", "-c", "release", "--jobs", "2"]),
                   ("models", ["bench/scripts/setup_models.sh"])]
                # The tests of #21 also cover prepared weights, which the stack has too.
                + [test(name, "memory" if name == "stack" else name) for name in names]
                + [run(f"smoke-{name}") for name in names if name != "main"]
                + halves("memory", "queue"))
    if block == 4:
        # Enough on its own on a Mac that ran nothing before: what is done there is skipped.
        return [("build-main", build("main", engines)), ("build-landing", build("landing", engines)),
                ("clips", ["bench/scripts/setup_perf.sh"]),
                ("tool", ["swift", "build", "--package-path", "bench", "-c", "release", "--jobs", "2"]),
                ("models", ["bench/scripts/setup_models.sh"]), test("landing", "landing"), run("smoke-landing"),
                *halves("final")]
    if block == 2:
        return halves("untrimmed-stack", "prepared", "untrimmed-small", "prepared-small")
    # On an M4 Pro the trimmed window was slower and less accurate (#59), so it comes last.
    warm = lambda model: ["python3", "engine/diagnostics/warm.py", str(engines / "stack"), model,
                          *clips(1.5, 4), "--rounds", "12"]
    return [("warm-base", warm(BASE)), ("warm-small", warm(SMALL)), run("small-q8"), run("small-q5"), *halves("trim")]


class Queue:
    def __init__(self, options):
        self.results, self.engines = options.output.resolve(), options.engines.resolve()
        for folder in (self.engines, self.results / "done", self.results / "logs"):
            folder.mkdir(parents=True, exist_ok=True)
        self.block, self.until, self.began = options.block, options.until, time.monotonic()

    def say(self, text):
        line = f"{datetime.now():%m-%d %H:%M:%S} {text}"
        print(line, flush=True)
        with open(self.results / "status.txt", "a") as file:
            file.write(line + "\n")

    def wait_until_free(self, light):
        told = False
        while not (on_mains() and (light or idle_seconds() >= IDLE_BEFORE_START and not dictating())):
            if datetime.now() >= self.until:
                self.say("the time is up")
                sys.exit(11)
            if time.monotonic() - self.began > LAST_START:
                sys.exit(10)
            if not told:
                self.say(f"waiting: idle {idle_seconds():.0f} s, mains {on_mains()}")
                told = True
            time.sleep(20)
        if datetime.now() >= self.until:
            sys.exit(11)
        if time.monotonic() - self.began > LAST_START:
            sys.exit(10)

    def attempt(self, name, command, light):
        """Runs one step. Returns "done", "failed" or "disturbed"."""
        self.say(f"{name}: start, load {os.getloadavg()[0]:.1f}")
        log = self.results / "logs" / f"{name}.txt"
        if light:
            command = ["taskpolicy", "-b", "nice", "-n", "19", *command]
        with open(log, "w") as file:
            # Its own group, so that stopping it also stops the engines it started.
            process = subprocess.Popen(command, cwd=ROOT, stdout=file, stderr=subprocess.STDOUT, start_new_session=True)
            while process.poll() is None:
                time.sleep(5)
                if not on_mains() or (not light and idle_seconds() < BACK):
                    os.killpg(process.pid, signal.SIGTERM)
                    try:
                        process.wait(timeout=10)
                    except subprocess.TimeoutExpired:
                        os.killpg(process.pid, signal.SIGKILL)
                        process.wait()
                    return "disturbed"
        text = log.read_text(errors="replace")
        if "\nDISTURBED" in text or "STOP: " in text:
            return "disturbed"
        return "done" if process.returncode == 0 else "failed"

    def work(self):
        for name, command in steps(self.block, self.engines, self.results):
            marker, light = self.results / "done" / name, name.startswith(LIGHT)
            while not marker.exists():
                self.wait_until_free(light)
                outcome = self.attempt(name, command, light)
                self.say(f"{name}: {outcome}")
                if outcome == "disturbed":
                    continue
                marker.write_text(outcome + "\n")
                if not light:
                    time.sleep(30)  # lets the Mac cool down a little
            if marker.read_text().strip() == "failed" and (light or name.startswith("smoke")):
                marker.unlink()  # so that the step runs again once its cause is fixed
                self.say(f"stopped, because what follows needs {name}")
                sys.exit(1)
        self.say(f"block {self.block} is finished")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("block", type=int, choices=[1, 2, 3, 4])
    parser.add_argument("engines", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--until", type=lambda text: datetime.strptime(text, "%Y-%m-%d %H:%M"), required=True)
    Queue(parser.parse_args()).work()


if __name__ == "__main__":
    main()
