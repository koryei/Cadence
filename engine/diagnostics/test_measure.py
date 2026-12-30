#!/usr/bin/env python3
"""Checks `measure.py --compare` against a stand-in engine, so the harness needs no Mac.

The comparison is what decides whether a shorter window is acceptable: it must say that every clip
kept its text, and it must fail when one did not. This test proves both, with a stand-in that speaks
the session protocol instead of a GPU and a speech model.

  python3 engine/diagnostics/test_measure.py
"""
import math
import os
import struct
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path

MEASURE = Path(__file__).resolve().parent / "measure.py"

# Answers `transcribe ID PATH` the way the engine does. With `--trim-ms` it reports the smaller
# numbers a trimmed window would have, and with WB_STAND_IN_DIFFERS=1 it also invents a sentence
# for clips longer than 10 s, which is the failure the comparison exists to catch.
STAND_IN = '''#!/usr/bin/env python3
import json, sys, wave

trim = "--trim-ms" in sys.argv
margin_ms = int(sys.argv[sys.argv.index("--trim-ms") + 1]) if trim else 0
invents = trim and len(sys.argv) > 2 and "DIFFERS" in sys.argv[2]
print(json.dumps({"event": "ready"}), flush=True)
for line in sys.stdin:
    parts = line.split(" ", 2)
    if len(parts) < 3:
        print(json.dumps({"event": "error", "id": 0, "message": "usage"}), flush=True)
        continue
    with wave.open(parts[2].strip()) as clip:
        seconds = clip.getnframes() / 16000
    frames = int(seconds * 100)
    text = "the same words"
    if invents and seconds > 10:
        text = "the same words and a sentence nobody said"
    if trim:
        positions = min(1500, (frames + margin_ms // 10) // 2)
        encoded, encode_ms = min(30000, (2 * positions + 1) * 10), 5.0 + 41.0 * positions / 1500
    else:
        encoded, encode_ms = 30000, 46.0
    print(json.dumps({"event": "result", "id": int(parts[1]), "text": text, "no_speech": 0.01,
                      "hit_limit": False, "audio_ms": frames * 10, "encoded_ms": encoded,
                      "windows": 1, "retries": 0, "load_ms": 2.0, "mel_ms": 1.0,
                      "encode_ms": round(encode_ms, 3), "decode_ms": 10.0,
                      "total_ms": round(encode_ms + 12.0, 3)}), flush=True)
'''


def clip(path, seconds):
    """A WAV file of `seconds` of a tone, 16-bit, mono, 16 kHz."""
    frames = int(seconds * 16000)
    with wave.open(str(path), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(16000)
        file.writeframes(struct.pack(f"<{frames}h", *[int(2000 * math.sin(i / 20)) for i in range(frames)]))


class Compare(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.engine = self.root / "stand_in.py"
        self.engine.write_text(STAND_IN, encoding="utf-8")
        self.engine.chmod(0o755)
        self.clips = self.root / "clips"
        self.clips.mkdir()
        for seconds in (1.5, 5.0, 15.0):
            clip(self.clips / f"clip-{seconds:g}s.wav", seconds)

    def tearDown(self):
        self.folder.cleanup()

    def run_compare(self, model="model.bin"):
        return subprocess.run([sys.executable, str(MEASURE), str(self.engine), str(self.root / model), str(self.clips),
                               "--compare", "--rounds", "1", "--lengths", "1.5,5,15"],
                              capture_output=True, text=True, timeout=120, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})

    def test_identical_text_passes_and_shows_what_the_window_cost(self):
        result = self.run_compare()
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("identical for 3 of 3 clips", result.stdout)
        # One table row per clip length, with the minutes of audio the encoder was given.
        for length in ("1.5 s", "5 s", "15 s"):
            self.assertIn(f"| {length} | 1 | 1 |", result.stdout)
        self.assertIn("Every clip kept its text", result.stdout)

    def test_a_clip_that_changed_text_fails_the_run(self):
        result = self.run_compare("DIFFERS.bin")
        self.assertEqual(result.returncode, 1, result.stderr + result.stdout)
        self.assertIn("identical for 2 of 3 clips", result.stdout)
        self.assertIn("clip-15s.wav", result.stdout)
        self.assertIn("a sentence nobody said", result.stdout)
        self.assertIn("1 of 3 clips changed text", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
