"""The marker's hard rules, with the worst possible model. Every sentence is invented.

    python3 bench/tagger/test_guard.py
"""
import unittest

import guard

MUST_STAY = ["hardly", "except", "never", "unless", "not", "only", "don't", "won't", "can't", "isn't",
             "doesn\u2019t", "cannot", "without", "barely", "nothing", "neither", "nor", "until", "Not,", "NEVER.",
             "not-so-good"]


def after(text, drop, threshold=0.9):
    """What is left when the model is certain about the words at the places in `drop`."""
    tokens = text.split()
    return guard.clean(text, [1.0 if i in drop else 0.0 for i in range(len(tokens))], threshold)


class HardRules(unittest.TestCase):
    def test_protected_words_stay_when_the_model_is_certain(self):
        for word in MUST_STAY:
            tokens = ["we", "um", word, "ship", "it", "today"]
            dropped = guard.decide(tokens, [1.0] * 6, 0.5)
            self.assertFalse(dropped[2], word)

    def test_an_unsure_model_changes_nothing(self):
        text = "So um send the the report"
        self.assertEqual(guard.clean(text, [0.89] * 6, 0.9), text)
        self.assertEqual(guard.clean(text, [float("nan")] * 6, 0.9), text)

    def test_a_not_is_never_left_on_the_wrong_side(self):
        text = "Ship it Tuesday, no wait, not Tuesday, Friday."
        self.assertEqual(after(text, {2, 3, 4, 6}), text)

    def test_hesitations_beside_a_not_may_go(self):
        self.assertEqual(after("We do not, um, agree", {3}), "We do not agree")

    def test_no_goes_only_with_what_it_takes_back(self):
        self.assertEqual(after("Meet on Tuesday, no wait, Friday.", {2, 3, 4}), "Meet on Friday.")
        for text, drop in [("There is no reason", {2}), ("No wait, stop the release", {0, 1}),
                           ("On Tuesday, no, Friday", {1, 2})]:
            self.assertEqual(after(text, drop), text)

    def test_a_text_never_disappears(self):
        self.assertEqual(after("um uh", {0, 1}), "um uh")
        self.assertEqual(guard.clean("", [], 0.9), "")

    def test_scores_must_match_the_words(self):
        with self.assertRaises(ValueError):
            guard.decide(["one", "two"], [1.0], 0.5)


class Marks(unittest.TestCase):
    def test_gaps_are_closed_neatly(self):
        self.assertEqual(after("Um, send it, uh, today.", {0, 3}), "Send it today.")
        self.assertEqual(after("Send it today, you know.", {3, 4}), "Send it today.")


if __name__ == "__main__":
    unittest.main()
