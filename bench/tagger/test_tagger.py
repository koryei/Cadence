"""Checks on the marker's data and scoring. No model needed. Every sentence is invented.

    python3 bench/tagger/test_tagger.py
"""
import random
import unittest

import clips
import data
import evaluate
import frames
import guard


def left(words, drop):
    return " ".join(w for w, d in zip(words, drop) if not d)


class Labels(unittest.TestCase):
    def test_the_abandoned_first_try_is_what_goes(self):
        said = "move the move the budget call to Tuesday no wait Friday".split()
        drop = data.align(said, "move the budget call to Friday".split())
        self.assertEqual([i for i, d in enumerate(drop) if d], [0, 1, 7, 8, 9])

    def test_a_reworded_pair_is_refused(self):
        self.assertIsNone(data.align("send the file".split(), "send this file".split()))

    def test_marked_chat_is_read(self):
        words, drop = data.marked("{D Well, } [ we, + {F uh, } we ] like <laughter> {C and } want it.")
        self.assertEqual(left(words, drop), "we like and want it.")

    def test_a_label_that_breaks_the_guard_is_skipped(self):
        words, drop = frames.parse("Ship it [not today, no wait,] today.")
        self.assertIsNone(data.row(words, drop, "test"))
        self.assertIsNotNone(data.row(*frames.parse("Ship it [today, no wait,] tomorrow."), "test"))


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
    def test_right_and_wrong_deletions_are_told_apart(self):
        wanted, before = "ask Dana by Friday", "ask um Dana by Tuesday no wait Friday"
        good = clips.clip(wanted, before, "ask Dana by Friday")
        self.assertEqual((good["extra"], good["right"], good["lost"], good["after"]), (4, 4, 0, 0))
        bad = clips.clip(wanted, before, "ask um by Tuesday no wait Friday")
        self.assertEqual((bad["right"], bad["lost"]), (0, 1))

    def test_a_number_written_in_words_is_not_a_word_to_leave_out(self):
        same = clips.clip("in 1905", "in nineteen oh five", "in nineteen oh five")
        self.assertEqual((same["extra"], same["lost"]), (0, 0))


if __name__ == "__main__":
    unittest.main()
