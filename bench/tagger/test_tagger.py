"""Checks on the marker's data and scoring. No model needed. Every sentence is invented.

    python3 bench/tagger/test_tagger.py
"""
import pathlib
import random
import tempfile
import unittest

import clips
import data
import evaluate
import frames
import guard
import rambling


def left(words, drop):
    return " ".join(w for w, d in zip(words, drop) if not d)


class Labels(unittest.TestCase):
    def test_the_abandoned_first_try_is_what_goes(self):
        said = "move the move the budget call to Tuesday no wait Friday".split()
        drop = data.align(said, "move the budget call to Friday".split())
        self.assertEqual([i for i, d in enumerate(drop) if d], [0, 1, 7, 8, 9])

    def test_a_reworded_pair_is_refused(self):
        self.assertIsNone(data.align("send the file".split(), "send this file".split()))

    def test_a_label_the_guard_would_not_allow_is_never_taught(self):
        words, drop = frames.parse("Ship it [not today, no wait,] today.")
        self.assertNotIn(1, data.row(words, drop, "test")["drop"])
        words, drop = frames.parse("Ship it [today, no wait,] tomorrow.")
        self.assertEqual(data.row(words, drop, "test")["drop"], [int(d) for d in drop])

    def test_a_trigger_on_its_own_is_taught_as_keep(self):
        words, drop = frames.parse("It was, [I mean,] fine.")
        self.assertEqual(data.row(words, drop, "test")["drop"], [0] * 5)


AMI_WORDS = ("So", "we", "we", "um", "ship", "w", "it", ".")


class Meetings(unittest.TestCase):
    """The corpus reader, on an invented meeting in the corpus's own file format."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        words = "".join(f'<w nite:id="w{i}"{" punc=\'true\'" if w == "." else ""}>{w}</w>' for i, w in enumerate(AMI_WORDS))
        kind = '<nite:pointer role="dsfl-type" href="t.xml#id(ami_dsfl_{})"/>'.format
        child = '<nite:child href="w.xml#id(w{})"/>'.format
        marks = (f"<dsfl>{kind(12)}<dsfl>{kind(19)}{child(1)}</dsfl><dsfl>{kind(18)}{child(2)}</dsfl></dsfl>"
                 f"<dsfl>{kind(5)}{child(3)}</dsfl><dsfl>{kind(16)}{child(5)}</dsfl>")
        for name, body in (("words", words), ("disfluency", marks)):
            (self.folder / name).mkdir()
            (self.folder / name / f"M1.A.{name}.xml").write_text(
                f'<nite:root xmlns:nite="http://nite.sourceforge.net/">{body}</nite:root>')

    def test_stumbles_are_found_and_half_words_vanish(self):
        _, words, drop = data.ami_speaker(self.folder, "M1.A")
        self.assertEqual([(w, d) for w, d in zip(words, drop) if w],
                         [("So", False), ("we", True), ("we", False), ("um", True), ("ship", False), ("it.", False)])


class Rambling(unittest.TestCase):
    def test_taking_the_stumbles_out_gives_the_clean_text_back(self):
        r = random.Random(5)
        texts = [rambling.fill(t, r) for t in rambling.paragraphs("train")]
        pool, others = rambling.nouns(texts), [s for t in texts for s in rambling.sentences(t)]
        harmless = {word for phrase in rambling.HARMLESS for word in phrase.split()}
        stumbles = 0
        for text in texts * 5:
            words, drop = rambling.ramble(text, others, pool, r)
            stumbles += any(drop)
            clean = iter(data.spoken([w for w, d in zip(words, drop) if not d]).split())
            # Every word of the clean text is still there, in order. Only "I mean" and the like are extra.
            for word in data.spoken(text.split()).split():
                found = next(clean)
                while found != word:
                    self.assertIn(found, {guard.plain(w) for w in harmless}, text)
                    found = next(clean)
        self.assertGreater(stumbles, 200)

    def test_validation_dictations_are_not_trained_on(self):
        train, valid = ({data.spoken(s) for t in rambling.paragraphs(p) for s in rambling.sentences(t)} for p in ("train", "valid"))
        self.assertEqual(train & valid, set())


class Exam(unittest.TestCase):
    def test_shared_text_is_left_out_of_training(self):
        clips = [{"reference": "the quiet harbor wakes before the first boat leaves", "spoken": "nothing like it"}]
        shared = {"words": "Um, the quiet harbor wakes before the first, boat left".split()}
        trick = {"words": "He said hardly a soul came. Right?".split()}
        fine = {"words": "the quiet harbor wakes early".split()}
        self.assertEqual(data.without_exam([shared, trick, fine], clips, [["Hardly", "a", "soul", "came"]]), [fine])

    def test_trick_sentences_are_not_in_the_dictations(self):
        made = f" {' '.join(data.spoken(t.split()) for p in ('train', 'valid') for t in rambling.paragraphs(p))} "
        for row in evaluate.tricks():
            self.assertNotIn(f" {data.spoken(row['words'])} ", made)


class Windows(unittest.TestCase):
    def test_a_long_dictation_is_read_in_overlapping_halves(self):
        try:
            import model
        except ImportError:
            self.skipTest("needs torch")
        words = [str(i) for i in range(501)]
        self.assertEqual(model.in_windows(words, lambda part: [float(w) for w in part]), [float(w) for w in words])


class Sentences(unittest.TestCase):
    def test_trick_sentences_are_not_in_the_training_frames(self):
        r = random.Random(1)
        made = {" ".join(map(guard.plain, frames.example(r)[0])) for _ in range(5000)}
        for row in evaluate.tricks():
            self.assertNotIn(" ".join(map(guard.plain, row["words"])), made)

    def test_the_guard_allows_every_right_answer(self):
        for row in evaluate.tricks():
            protected = [w for w, d in zip(row["words"], row["drop"]) if d and guard.is_protected(w)]
            self.assertEqual(protected, [], row["words"])


class Scores(unittest.TestCase):
    def test_words_that_were_not_taught_are_not_scored(self):
        row = {"words": "we ship it um today".split(), "drop": [None, 0, 0, 1, 0]}
        self.assertEqual(evaluate.tally([row], [[1.0, 1.0, 0.0, 1.0, 0.0]], 0.9)[:3], (1, 1, 0))

    def test_right_and_wrong_deletions_are_told_apart(self):
        wanted, before = "ask Dana by Friday", "ask um Dana by Tuesday no wait Friday"
        good = clips.clip(wanted, before, "ask Dana by Friday")
        self.assertEqual((good["extra"], good["right"], good["lost"], good["after"]), (4, 4, 0, 0))
        bad = clips.clip(wanted, before, "ask um by Tuesday no wait Friday")
        self.assertEqual((bad["right"], bad["lost"]), (0, 1))

    def test_a_number_written_in_words_is_not_a_word_to_leave_out(self):
        same = clips.clip("in 1905", "in nineteen oh five", "in nineteen oh five")
        self.assertEqual((same["extra"], same["lost"]), (0, 0))

    def test_a_range_holds_the_rate_it_is_about(self):
        rows = [{"right": n % 3, "dropped": 2} for n in range(60)]
        low, high = map(float, clips.interval(rows, ("right",), "dropped").split(" to "))
        self.assertTrue(37 < low < 42 and 58 < high < 63)  # by hand: 50, give or take 10.3


if __name__ == "__main__":
    unittest.main()
