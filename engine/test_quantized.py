#!/usr/bin/env python3
"""Checks that the engine reads 8-bit (Q8_0) weights correctly, on a Mac with Apple silicon.

It needs an 8-bit model, and the same model expanded to 16 bits by bench/scripts/unquantize.cpp. Both
hold the same weights, but the engine reads them with different GPU code. So the two must write the
same tokens with nearly the same confidence. A weight read from the wrong place, or with the wrong
scale, changes both.

  python3 engine/test_quantized.py build/engine/whisper_blood Q8.bin EXPANDED.bin SPEECH.wav
"""
import json
import struct
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path

TIMEOUT = 120  # seconds; only a hang takes this long
# Expanding rounds every weight to 16 bits, which moves the average log probability a little.
CONFIDENCE_LIMIT = 0.01
FTYPE_AT = 44  # where the header says how the weights are stored
FTYPE_FP16, FTYPE_Q8 = 1, 2007
engine, q8, expanded, speech = "", "", "", ""


def run(*arguments, **settings):
    return subprocess.run([engine, *map(str, arguments)], capture_output=True, timeout=TIMEOUT, **settings)


def windows(model, recording):
    return json.loads(run("transcribe", model, recording, "--json", check=True).stdout)["windows"]


class QuantizedTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def assert_same(self, recording):
        ours, reference = windows(q8, recording), windows(expanded, recording)
        self.assertTrue(any(window["tokens"] for window in reference), "nothing was heard, so nothing was compared")
        self.assertEqual([w["tokens"] for w in ours], [w["tokens"] for w in reference])
        for mine, other in zip(ours, reference):
            gap = abs(mine["avg_logprob"] - other["avg_logprob"])
            print(f"confidence {mine['avg_logprob']:.5f}, expanded {other['avg_logprob']:.5f}")
            self.assertLess(gap, CONFIDENCE_LIMIT)
        return ours

    def test_short_recording(self):
        self.assert_same(speech)

    def test_long_recording_decodes_several_parts_at_once(self):
        """From 60 seconds on the decoder works on several rows, which 8-bit weights handle one by one."""
        target = self.folder / "long.wav"
        with wave.open(speech) as clip, wave.open(str(target), "wb") as out:
            out.setparams(clip.getparams())
            sound = clip.readframes(clip.getnframes())
            out.writeframes(sound * (70 * clip.getframerate() // clip.getnframes() + 1))
        self.assertGreater(max(window["lane"] for window in self.assert_same(target)), 0, "only one part was decoded")

    def test_prepared_weights_give_the_same_text(self):
        prepared = self.folder / "weights"
        run("prepare", q8, prepared, check=True)
        text = run("transcribe", q8, speech, check=True).stdout.decode().removesuffix("\n")
        answers = run("session", q8, prepared, input=f"transcribe 1 {speech}\n".encode(), check=True).stdout.splitlines()
        ready, result = map(json.loads, answers)
        self.assertEqual(ready["weights"], "mapped")
        self.assertEqual(result["text"], text)

    def assert_refused(self, content, reason):
        broken = self.folder / "broken.bin"
        broken.write_bytes(content)
        answer = run("info", broken)
        self.assertEqual(answer.returncode, 1, answer)
        self.assertIn(reason, answer.stderr.decode())

    def test_damaged_files_are_refused(self):
        def labelled(path, ftype):
            content = bytearray(Path(path).read_bytes())
            struct.pack_into("<I", content, FTYPE_AT, ftype)
            return content

        self.assert_refused(labelled(q8, FTYPE_FP16), "has type 8, expected type 1")
        self.assert_refused(labelled(expanded, FTYPE_Q8), "has type 1, expected type 8")
        self.assert_refused(Path(q8).read_bytes()[:-1], "ends past the end of the file")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    engine, q8, expanded, speech = sys.argv[1:]
    unittest.main(argv=sys.argv[:1])
