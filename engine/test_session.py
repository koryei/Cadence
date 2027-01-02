#!/usr/bin/env python3
"""Checks `whisper_blood session` against the contract in PLAN.md, using a real engine binary.

It needs a Mac with Apple silicon, a built engine, a speech model and two different recordings
(16-bit PCM, mono, 16 kHz WAV) that contain speech. Example, after engine/build.sh:

  python3 engine/test_session.py build/engine/whisper_blood ggml-base.en.bin first.wav second.wav
"""
import argparse
import json
import os
import queue
import re
import resource
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import wave
from pathlib import Path

TIMEOUT = 120  # seconds; only a hang takes this long
# Each request on the 100-second recording uses several buffers of 3 MB or more, so failing to free
# just one of them adds over 90 MB, about twice the limit.
MEMORY_REQUESTS = 30
MEMORY_LIMIT_MB = 48
options = None


def one_shot(path):
    """What the `transcribe` command prints, without the outer line ending."""
    run = subprocess.run([options.engine, "transcribe", options.model, str(path)],
                         capture_output=True, timeout=TIMEOUT, check=True)
    return run.stdout.decode("utf-8", "replace").removesuffix("\n")


def memory_mb(pid):
    """Memory the process holds. On a Mac, only `footprint` includes the GPU buffers."""
    if sys.platform != "darwin":
        return int(subprocess.check_output(["ps", "-o", "rss=", "-p", str(pid)])) / 1024
    report = subprocess.check_output(["footprint", str(pid)], text=True)
    found = re.search(r"Footprint:\s*([\d.]+)\s*(KB|MB|GB)", report)
    if not found:
        raise RuntimeError(f"cannot read the output of footprint:\n{report}")
    return float(found[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[found[2]]


class Session:
    """One running engine. A thread reads its output, so a silent engine cannot hang the test."""

    def __init__(self, *prepared, model=None):
        self.process = subprocess.Popen([options.engine, "session", model or options.model, *prepared],
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.lines = queue.Queue()
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        for line in self.process.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def send(self, line):
        self.process.stdin.write(line.encode() + b"\n")
        self.process.stdin.flush()

    def event(self):
        line = self.lines.get(timeout=TIMEOUT)
        return None if line is None else json.loads(line)

    def ask(self, number, path):
        self.send(f"transcribe {number} {path}")
        return self.event()

    def finish(self):
        """Ends the input and returns the exit code."""
        self.process.stdin.close()
        return self.process.wait(timeout=TIMEOUT)

    def kill(self):
        self.process.kill()
        self.process.wait()
        self.reader.join()
        self.process.stdout.close()
        try:
            self.process.stdin.close()
        except BrokenPipeError:
            pass


class SessionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.folder = Path(folder.name)
        cls.long = cls.folder / "long.wav"
        cls.join_clips(cls.long, seconds=100)
        cls.expected = {path: one_shot(path) for path in (options.first, options.second, cls.long)}
        if not cls.expected[options.first] or cls.expected[options.first] == cls.expected[options.second]:
            raise RuntimeError("the two recordings must contain different speech")

    @staticmethod
    def join_clips(target, seconds):
        """Repeats both clips. From 60 seconds on, the engine works on several sections at once."""
        clips = []
        for path in (options.first, options.second):
            with wave.open(str(path)) as clip:
                clips.append(clip.readframes(clip.getnframes()))
        pair = b"".join(clips)
        with wave.open(str(target), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(16000)
            out.writeframes(pair * (seconds * 32000 // len(pair) + 1))

    def start(self, wait=True):
        session = Session()
        self.addCleanup(session.kill)
        if wait:
            self.assertEqual(session.event(), {"event": "ready"})
        return session

    def assert_result(self, event, number, path):
        self.assertEqual((event["event"], event["id"]), ("result", number), event)
        self.assertEqual(event["text"], self.expected[path])
        self.assertIsInstance(event["hit_limit"], bool)
        self.assertTrue(0 <= event["no_speech"] <= 1, event)

    def assert_error(self, event, number):
        self.assertEqual((event["event"], event["id"]), ("error", number), event)
        self.assertTrue(event["message"])

    def test_text_equals_one_shot_in_both_orders(self):
        for order in ((options.first, options.second), (options.second, options.first)):
            session = self.start()
            for number, path in enumerate(order, 1):
                self.assert_result(session.ask(number, path), number, path)

    def test_long_and_short_recordings_do_not_affect_each_other(self):
        session = self.start()
        order = (options.first, self.long, options.second, self.long, options.first)
        for number, path in enumerate(order, 1):
            self.assert_result(session.ask(number, path), number, path)

    def test_a_draft_says_the_same_as_a_transcription(self):
        session = self.start()
        for number, path in enumerate((options.first, self.long, options.second), 1):
            session.send(f"draft {number} {path}")
            self.assert_result(session.event(), number, path)

    def test_an_abandoned_draft_leaves_no_trace(self):
        session = self.start()
        number = 0
        # At different moments, to stop it while it listens and while it writes.
        for delay in (0.02, 0.1, 0.3):
            number += 1
            session.send(f"draft {number} {self.long}")
            time.sleep(delay)
            session.send("abandon")
            self.assert_error(session.event(), number)
            for path in (options.first, options.second):
                number += 1
                self.assert_result(session.ask(number, path), number, path)
        # The next request ends a draft too, and is answered itself.
        session.send(f"draft 98 {self.long}")
        time.sleep(0.1)
        self.assert_error(session.ask(99, options.first), 98)
        self.assert_result(session.event(), 99, options.first)
        # With no draft to abandon, the line means nothing.
        session.send("abandon")
        self.assert_result(session.ask(100, options.second), 100, options.second)

    def test_path_with_spaces(self):
        path = self.folder / "two  spaces and one.wav"
        shutil.copy(options.first, path)
        self.assert_result(self.start().ask(1, path), 1, options.first)

    def test_bad_requests_do_not_end_the_session(self):
        session = self.start()
        self.assert_error(session.ask(1, self.folder / "missing.wav"), 1)
        broken = self.folder / "broken.wav"
        broken.write_bytes(b"this is not a recording")
        self.assert_error(session.ask(2, broken), 2)
        session.send("nonsense")
        self.assert_error(session.event(), 0)
        session.send("transcribe 3")
        self.assert_error(session.event(), 3)
        self.assert_result(session.ask(4, options.first), 4, options.first)

    def test_requests_sent_before_ready_are_answered_in_order(self):
        session = self.start(wait=False)
        session.send(f"transcribe 1 {options.first}")
        session.send(f"transcribe 2 {options.second}")
        self.assertEqual(session.event(), {"event": "ready"})
        self.assert_result(session.event(), 1, options.first)
        self.assert_result(session.event(), 2, options.second)

    def test_end_of_input_answers_what_was_sent_and_exits_with_0(self):
        self.assertEqual(self.start().finish(), 0)
        session = self.start()
        session.send(f"transcribe 1 {options.first}")
        self.assertEqual(session.finish(), 0)
        self.assert_result(session.event(), 1, options.first)
        self.assertIsNone(session.event())

    def test_closed_output_ends_the_session(self):
        process = subprocess.Popen([options.engine, "session", options.model],
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        self.addCleanup(process.stdin.close)
        process.stdout.readline()
        process.stdout.close()
        process.stdin.write(f"transcribe 1 {options.first}\n".encode())
        process.stdin.flush()
        process.wait(timeout=TIMEOUT)  # the input is still open, so only the closed output can end it

    def test_repeated_requests_do_not_grow_memory(self):
        session = self.start()
        # The first requests may still claim memory that is then kept and reused.
        for number in range(1, 6):
            session.ask(number, self.long)
        before = memory_mb(session.process.pid)
        for number in range(6, 6 + MEMORY_REQUESTS):
            self.assert_result(session.ask(number, self.long), number, self.long)
        growth = memory_mb(session.process.pid) - before
        self.assertLess(growth, MEMORY_LIMIT_MB, f"{MEMORY_REQUESTS} requests added {growth:.0f} MB")


class PreparedWeightsTest(unittest.TestCase):
    """The file from `prepare` saves memory. Nothing that happens to it may cost anyone their text."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.file = Path(folder.name) / "weights with spaces"
        self.partial = Path(f"{self.file}.partial")

    def prepare(self, **settings):
        return subprocess.run([options.engine, "prepare", options.model, str(self.file)],
                              capture_output=True, text=True, timeout=TIMEOUT, **settings)

    def assert_session_uses(self, source):
        session = Session(str(self.file))
        self.addCleanup(session.kill)
        self.assertEqual(session.event(), {"event": "ready", "weights": source})
        self.assertEqual(session.ask(1, options.first)["text"], one_shot(options.first))

    def test_same_text_from_the_prepared_file(self):
        self.assertEqual(self.prepare().stdout, "prepared\n")
        self.assert_session_uses("mapped")
        self.assertEqual(self.prepare().stdout, "already prepared\n")

    def test_missing_short_or_foreign_file_is_ignored(self):
        self.assert_session_uses("copied")
        self.prepare()
        whole = self.file.stat().st_size
        for size in (0, whole // 2, whole - 1):
            os.truncate(self.file, size)
            self.assert_session_uses("copied")
        # Right size, but the last part, which names the model it belongs to, is all zeros.
        os.truncate(self.file, whole)
        self.assert_session_uses("copied")

    def test_prepare_repairs_a_changed_file_and_ignores_leftovers(self):
        self.partial.write_bytes(b"left by a crash")
        self.prepare()
        good = self.file.read_bytes()
        with self.file.open("r+b") as file:
            file.seek(len(good) // 2)
            file.write(bytes([good[len(good) // 2] ^ 1]))
        self.assertEqual(self.prepare().stdout, "prepared\n")
        self.assertEqual(self.file.read_bytes(), good)
        self.assertFalse(self.partial.exists())

    def test_file_made_from_a_replaced_model_is_ignored(self):
        model = Path(self.file.parent, "model.bin")
        shutil.copyfile(options.model, model)
        command = [options.engine, "prepare", str(model), str(self.file)]
        self.assertEqual(subprocess.run(command, capture_output=True, text=True, timeout=TIMEOUT).stdout, "prepared\n")
        # The same size, but written at another time, as when a model is downloaded again.
        changed = model.stat().st_mtime + 10
        os.utime(model, (changed, changed))
        for source in ("copied", "mapped"):
            session = Session(str(self.file), model=str(model))
            self.addCleanup(session.kill)
            self.assertEqual(session.event(), {"event": "ready", "weights": source})
            self.assertEqual(session.ask(1, options.first)["text"], one_shot(options.first))
            subprocess.run(command, capture_output=True, timeout=TIMEOUT)

    def test_ending_a_preparation_never_leaves_a_wrong_file(self):
        """The app ends it at once when somebody starts to dictate."""
        for delay in (0.02, 0.05, 0.1, 0.2, 0.4):
            process = subprocess.Popen([options.engine, "prepare", options.model, str(self.file)],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(delay)
            process.kill()
            process.wait(timeout=TIMEOUT)
            # Either not there yet or complete.
            self.assert_session_uses("mapped" if self.file.exists() else "copied")
        self.prepare()
        self.assertFalse(self.partial.exists())
        self.assert_session_uses("mapped")

    def test_running_out_of_space_leaves_everything_as_it_was(self):
        def allow_only_1_mb():  # Python ignores the signal, so writing fails as on a full disk.
            resource.setrlimit(resource.RLIMIT_FSIZE, (1 << 20, 1 << 20))

        self.file.write_bytes(b"older file")
        run = self.prepare(preexec_fn=allow_only_1_mb, restore_signals=False)
        self.assertEqual(run.returncode, 1)
        self.assertIn("cannot write", run.stderr)
        self.assertEqual(self.file.read_bytes(), b"older file")
        self.assertFalse(self.partial.exists())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("engine", type=lambda path: str(Path(path).resolve()))
    parser.add_argument("model", type=lambda path: str(Path(path).resolve()))
    parser.add_argument("first", type=lambda path: Path(path).resolve())
    parser.add_argument("second", type=lambda path: Path(path).resolve())
    options = parser.parse_args()
    unittest.main(argv=[sys.argv[0]], verbosity=2)
