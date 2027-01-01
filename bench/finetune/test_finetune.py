"""python3 bench/finetune/test_finetune.py: quick checks that need no model.

Those that need numpy or torch are skipped where these are missing.
"""
import importlib.util
import pathlib
import random
import struct
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import gate  # noqa: E402
import scripts  # noqa: E402
from unsaid import unsaid  # noqa: E402

needs_numpy = unittest.skipUnless(importlib.util.find_spec("numpy"), "numpy is not installed")
needs_torch = unittest.skipUnless(importlib.util.find_spec("torch"), "torch is not installed")


class Scripts(unittest.TestCase):
    def test_the_meant_text_never_holds_a_word_nobody_said(self):
        r = random.Random(5)
        for part in ("train", "validation"):
            for _ in range(1500):
                for said, meant in scripts.dictation(r, part, r.random() < .5):
                    self.assertEqual(unsaid(meant, said)[0], 0, (said, meant))

    def test_words_that_only_look_like_a_correction_stay(self):
        for frame in (f for part in (*scripts.KEEP.values(), scripts.KEEP_MORE) for f in part):
            said, meant = scripts.fill(random.Random(1), frame, False)
            if not any(slot in frame for slot in ("{count}", "{money}", "{time}")):  # those are written in figures
                self.assertEqual(said, meant)

    def test_clearing_by_voice_is_written_down(self):
        r = random.Random(2)
        both = [pair for _ in range(3000) for pair in scripts.dictation(r, "train") if "cratch that. " in pair[0]]
        self.assertGreater(len(both), 50)
        self.assertTrue(all("cratch that. " in meant for _, meant in both))

    def test_no_sentence_frame_is_on_both_sides(self):
        for frames in (scripts.FRAMES, scripts.KEEP):
            self.assertFalse(set(frames["train"]) & set(frames["validation"]))


class Gate(unittest.TestCase):
    RECORDS = [{"id": f"{source}{i}", "source": source, "said": "um we will meet at the station at noon", "meant": "We will meet at the station at noon."}
               for source in ("ami", "libritts") for i in range(60)] + [{"id": "s", "source": "silence", "said": "", "meant": ""}]

    def texts(self, **changed):
        return {r["id"]: r["meant"] for r in self.RECORDS} | changed

    def reasons(self, after, before=None):
        return gate.reasons_to_stop(gate.measure(self.RECORDS, before or self.texts()), gate.measure(self.RECORDS, after))

    def test_the_same_text_may_go_on(self):
        self.assertEqual(self.reasons(self.texts()), [])

    def test_one_planted_word_stops_it(self):
        self.assertIn("rose from 0.000%", self.reasons(self.texts(ami0="We will all meet at the station at noon."))[0])

    def test_words_over_silence_stop_it(self):
        self.assertIn("silence", self.reasons(self.texts(s="Thank you."))[0])

    def test_lost_words_stop_it(self):
        short = {f"libritts{i}": "We will meet at noon." for i in range(5)}
        self.assertIn("lost", self.reasons(self.texts(**short))[0])

    def test_a_lost_sentence_stops_it(self):
        self.assertIn("lost words clearly rose in ami", self.reasons(self.texts(**{f"ami{i}": "" for i in range(6)}))[0])

    def test_a_gain_in_one_source_cannot_hide_a_loss_in_another(self):
        before = self.texts(**{f"libritts{i}": "They might eat by a nation at noon." for i in range(60)})
        after = self.texts(**{f"ami{i}": "We shall meet at the station at noon." for i in range(40)})
        found = self.reasons(after, before)
        self.assertTrue(found[0].startswith("words nobody said clearly rose in ami"), found)

    def test_a_bad_habit_cannot_be_paid_for_with_better_hearing(self):
        # The starting model mishears a word in every clip. The tuned one hears perfectly.
        before = self.texts(**{f"{s}{i}": "We will meat at the station at noon." for s in ("ami", "libritts") for i in range(60)})
        self.assertEqual(self.reasons(self.texts(), before), [])
        habit = self.texts(**{f"ami{i}": "We will meet at the station at noon, honestly." for i in range(60)})
        self.assertTrue(any("honestly" in reason for reason in self.reasons(habit, before)))
        gone = self.texts(**{f"ami{i}": "We will meet." for i in range(3)})
        self.assertTrue(any("a stretch of words is gone" in reason for reason in self.reasons(gone, before)))

    def test_added_and_lost_words_decide_which_checkpoint_is_best(self):
        clean = gate.measure(self.RECORDS, self.texts(ami0="We will meet at the station at noon noon."))
        lossy = gate.measure(self.RECORDS, self.texts(ami0="We will."))
        self.assertLess(gate.rank(clean), gate.rank(lossy))

    def test_the_self_test_runs(self):
        gate.self_test(self.RECORDS, self.texts())


@needs_numpy
class Data(unittest.TestCase):
    def test_a_written_pair_must_keep_every_sentence(self):
        from build_data import honest
        self.assertEqual(honest("Um, send it at nine a m to Mia. Thanks.", "Send it at 9 a.m. to Mia. Thanks."),
                         [("Um, send it at nine a m to Mia.", "Send it at 9 a.m. to Mia."), ("Thanks.", "Thanks.")])
        self.assertIsNone(honest("Send it. The old plan. Scratch that.", "Send it."))
        self.assertIsNone(honest("Send it to Mia.", "Please send it to Mia."))

    def test_marks_are_tidied_after_words_are_left_out(self):
        from build_data import tidy
        self.assertEqual(tidy([(",", True), ("so", False), (",", True), (",", True), ("we", False), ("go", False), (",", True), (".", True)]), "So, we go.")

    def test_only_what_the_annotators_replaced_is_left_out(self):
        from build_data import left_out
        kinds = {"k1": "repeat", "k2": "reparandum", "k3": "reparans", "k4": "dm", "k5": "hesit"}

        def mark(kind, *inside):
            return f'<dsfl><nite:pointer role="dsfl-type" href="t.xml#id({kind})"/>{"".join(inside)}</dsfl>'

        def child(words):
            return f'<nite:child href="w.xml#{words}"/>'

        root = ET.fromstring('<r xmlns:nite="http://nite.sourceforge.net/">' + mark("k1", mark("k2", child("id(w.words1)..id(w.words2)")), mark("k3", child("id(w.words3)")))
                             + mark("k4", child("id(w.words4)")) + mark("k4", child("id(w.words5)..id(w.words6)")) + mark("k5", child("id(w.words7)")) + "</r>")
        text = dict(zip((f"w.words{i}" for i in range(1, 8)), ("the", "red", "the", "so", "you", "know", "um")))
        self.assertEqual(left_out(root, kinds, text), {f"w.words{i}" for i in (1, 2, 5, 6, 7)})

    def test_a_cut_window_says_where_the_next_sentence_starts(self):
        from build_data import WINDOW, Sentence, windows
        sentences = [Sentence(i * 4.0, i * 4.0 + 3.8, "a b", "A b.") for i in range(400)]
        cuts = 0
        for begin, end, inside, cut in windows(sentences, random.Random(0), "train"):
            self.assertLessEqual(end - begin, WINDOW + 1e-6)
            self.assertLessEqual(inside[-1].end, end)
            if cut is not None:
                cuts += 1
                self.assertAlmostEqual(end - begin, WINDOW)
                self.assertTrue(any(abs(s.start - begin - cut) < 1e-6 for s in sentences))
        self.assertGreater(cuts, 0)

    def test_an_eight_bit_file_reads_back(self):
        import numpy as np

        import ggml_file
        values = {"a.weight": np.random.default_rng(0).normal(size=(4, 64)).astype(np.float32), "a.bias": np.arange(4, dtype=np.float32)}
        values["a.weight"][1, :32] = 0
        with tempfile.TemporaryDirectory() as folder:
            template, result = pathlib.Path(folder) / "t.bin", pathlib.Path(folder) / "r.bin"
            head = struct.pack("<12i", 0x67676D6C, *[1] * 10, 2007) + struct.pack("<2i", 1, 1) + bytes(4) + struct.pack("<i", 1) + struct.pack("<i", 2) + b"hi"
            body = b""
            for name, kind, size in (("a.weight", 8, 8 * 34), ("a.bias", 0, 16)):
                shape = values[name].shape[::-1]
                body += struct.pack("<3i", len(shape), len(name), kind) + struct.pack(f"<{len(shape)}i", *shape) + name.encode() + bytes(size)
            template.write_bytes(head + body)
            ggml_file.write(template, values, result)
            again = ggml_file.read(result)
            self.assertEqual(result.read_bytes()[:len(head)], head)
            self.assertTrue((again["a.bias"] == values["a.bias"]).all())
            largest = np.abs(values["a.weight"]).reshape(-1, 32).max(1).repeat(32).reshape(4, 64)
            self.assertTrue((np.abs(again["a.weight"] - values["a.weight"]) <= largest / 127 * 0.51 + largest * 1e-3).all())
            with self.assertRaises(ValueError):
                ggml_file.write(template, {**values, "a.bias": np.full(4, np.nan)}, result)
            with self.assertRaises(KeyError):
                ggml_file.write(template, {"a.bias": values["a.bias"]}, result)


@needs_torch
class Target(unittest.TestCase):
    def setUp(self):
        from tuned import Tuned
        self.model = Tuned.__new__(Tuned)
        self.model.encode_text = lambda text: [ord(c) for c in text]

    def test_times_text_and_end(self):
        from tuned import ref
        t = ref.TS_BEGIN
        self.assertEqual(self.model.target([[0.2, 1.0, "a"], [1.5, 2.0, "b"]], None), [t + 10, 32, 97, t + 50, t + 75, 32, 98, t + 100, ref.EOT])

    def test_the_engine_moves_on_to_an_unfinished_sentence(self):
        from tuned import ref
        tokens = self.model.target([[0.2, 1.0, "a"], [1.5, 20.0, "b"]], 24.0)[:-1]
        pieces, move = ref.apply_window(tokens, -0.1, 0.0, 3000)
        self.assertEqual((len(pieces), move), (2, 2000))  # the end of the last whole sentence, 20 s

    def test_the_first_time_is_one_the_engine_allows(self):
        from tuned import ref
        self.assertLessEqual(self.model.target([[4.0, 5.0, "a"]], None)[0], ref.TS_BEGIN + 50)

    def test_silence_stops_where_the_engine_starts(self):
        from tuned import ref
        target = self.model.target([], None)
        self.assertEqual(list(zip(self.model.given(target), target)), [(ref.SOT, ref.NO_SPEECH), (ref.TS_BEGIN, ref.EOT)])
        # The engine lets the decoder stop there, and then writes nothing.
        low, high, _, _ = ref.next_ranges([ref.TS_BEGIN])
        self.assertTrue(low <= ref.EOT < high)
        speech = self.model.target([[0.0, 1.0, "a"]], None)
        self.assertEqual(self.model.given(speech), [ref.SOT, *speech[:-1]])

    def test_silence_is_silence(self):
        from tuned import ref
        self.assertEqual(self.model.target([], None), [ref.NO_SPEECH, ref.EOT])


if __name__ == "__main__":
    unittest.main()
