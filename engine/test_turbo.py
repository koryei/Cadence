#!/usr/bin/env python3
"""Checks a built engine with large-v3-turbo against the CPU port in bench/accuracy-lab.

It needs a Mac with Apple silicon, the 8-bit model and the speech that scripts/check_engine.sh
downloads. What should be heard is in engine/expected_turbo.json:

  python3 engine/test_turbo.py build/engine/whisper_blood ggml-large-v3-turbo-q8_0.bin jfk.wav

The tokens must be the same, and the engine must be as sure of them as the port is. A wrong kernel
shows in the second check long before it changes a word. This says nothing about speed.
"""
import argparse
import array
import json
import re
import subprocess
import tempfile
import time
import unittest
import wave
from pathlib import Path

TIMEOUT = 600  # seconds; a virtual GPU is slow, and only a hang takes this long
# Average log-probability per token. In the first runs on a Mac both sides agreed to about 0.0003.
TOLERANCE = 0.01
options = None


def write_piece(speech, piece, path):
    """Cuts the same samples as `cut` in bench/accuracy-lab/engine_reference.py."""
    with wave.open(str(speech)) as source:
        rate = source.getframerate()
        pcm = array.array("h", source.readframes(source.getnframes()))
    part = pcm[int(piece["start"] * rate):int(piece["end"] * rate)]
    part = array.array("h", (int(value * piece["gain"]) for value in part)) * piece["times"]
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, rate, 0, "NONE", ""))
        out.writeframes(part.tobytes())


def footprint(pid):
    report = subprocess.run(["footprint", str(pid)], capture_output=True, text=True).stdout
    found = re.search(r"Footprint:\s*([\d.]+\s*\w+)", report)
    return found[1] if found else "unknown"


class TurboTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.folder = Path(folder.name)
        cls.pieces = json.loads((Path(__file__).parent / "expected_turbo.json").read_text())["pieces"]
        for piece in cls.pieces:
            write_piece(options.speech, piece, cls.path(piece))

    @classmethod
    def path(cls, piece):
        return cls.folder / f"{piece['name']}.wav"

    def assert_windows(self, way, *flags):
        for piece in self.pieces:
            with self.subTest(piece["name"], way=way):
                run = subprocess.run([options.engine, "transcribe", options.model, str(self.path(piece)), "--json", *flags],
                                     capture_output=True, text=True, timeout=TIMEOUT)
                self.assertEqual(run.returncode, 0, run.stderr)
                got = json.loads(run.stdout)["windows"]
                for g, want in zip(got, piece[way]):
                    print(f"{way}, {piece['name']}: avg_logprob {g['avg_logprob']:.4f}, port {want['avg_logprob']:.4f}; "
                          f"no_speech {g['no_speech']:.4f}, port {want['no_speech']:.4f}", flush=True)
                self.assertEqual([(w["first_frame"], w["tokens"]) for w in got],
                                 [(w["first_frame"], w["tokens"]) for w in piece[way]])
                for g, want in zip(got, piece[way]):
                    self.assertAlmostEqual(g["avg_logprob"], want["avg_logprob"], delta=TOLERANCE)
                    self.assertAlmostEqual(g["no_speech"], want["no_speech"], delta=TOLERANCE)

    def test_only_the_real_sound(self):
        self.assert_windows("real")

    def test_the_full_window(self):
        self.assert_windows("full", "--full-window")

    def test_a_session_reads_weights_and_silence_in_place(self):
        prepared = self.folder / "weights"
        command = [options.engine, "prepare", options.model, str(prepared)]
        for answer in ("prepared\n", "already prepared\n"):
            run = subprocess.run(command, capture_output=True, text=True, timeout=TIMEOUT)
            self.assertEqual((run.stdout, run.stderr), (answer, ""))
        with subprocess.Popen([options.engine, "session", options.model, str(prepared)],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as session:
            self.addCleanup(session.kill)
            self.assertEqual(json.loads(session.stdout.readline()), {"event": "ready", "weights": "mapped"})
            # Long, short, long: what one recording leaves in the caches must not reach the next.
            pieces = {piece["name"]: piece for piece in self.pieces}
            order = ["three times", "opening", "whole", "ending", "opening"]
            for number, name in enumerate(order, 1):
                session.stdin.write(f"transcribe {number} {self.path(pieces[name])}\n")
                session.stdin.flush()
                answer = json.loads(session.stdout.readline())
                self.assertEqual(answer.get("id"), number, answer)
                heard = " ".join(answer["text"].split())
                self.assertEqual(heard, " ".join("".join(w["text"] for w in pieces[name]["real"]).split()))
                print(f"session, {name}: encode {answer['encode_ms']} ms, decode {answer['decode_ms']} ms (on this machine)")
            # A draft says the same. An abandoned one ends early and changes nothing that follows.
            whole = self.path(pieces["whole"])

            def ask(line, pause=0.0):
                session.stdin.write(line + "\n")
                session.stdin.flush()
                time.sleep(pause)

            started = time.monotonic()
            ask(f"draft 10 {whole}")
            answer = json.loads(session.stdout.readline())
            full_time = time.monotonic() - started
            want = " ".join("".join(w["text"] for w in pieces["whole"]["real"]).split())
            self.assertEqual(" ".join(answer.get("text", "").split()), want, answer)
            ask(f"draft 11 {whole}", pause=full_time / 10)
            abandoned = time.monotonic()
            ask("abandon")
            answer = json.loads(session.stdout.readline())
            print(f"a draft took {full_time * 1000:.0f} ms, and abandoning one "
                  f"{(time.monotonic() - abandoned) * 1000:.0f} ms (on this machine)")
            self.assertEqual((answer["event"], answer["id"]), ("error", 11), answer)
            ask(f"transcribe 12 {whole}")
            answer = json.loads(session.stdout.readline())
            self.assertEqual(" ".join(answer.get("text", "").split()), want, answer)
            print(f"memory footprint of the session: {footprint(session.pid)} (on this machine)", flush=True)
            session.stdin.close()
            self.assertEqual(session.wait(timeout=TIMEOUT), 0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("engine", type=lambda path: str(Path(path).resolve()))
    parser.add_argument("model", type=lambda path: str(Path(path).resolve()))
    parser.add_argument("speech", type=Path)
    options = parser.parse_args()
    unittest.main(argv=["test_turbo.py"], verbosity=2)
