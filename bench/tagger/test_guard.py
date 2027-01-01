"""The marker's hard rules, with the worst possible model. Every sentence is invented.

    python3 bench/tagger/test_guard.py
"""
import random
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


def lone_triggers(tokens, dropped):
    """Dropped triggers with no dropped word of substance just before them.

    Written on its own, without the guard's helpers, so that it can catch a fault in them.
    """
    names, found = [guard.plain(t) for t in tokens], []
    phrases = ("no wait", "wait no", "sorry", "i mean", "actually", "scratch that", "make that", "or rather")
    cues = set(" ".join(phrases).split())
    for phrase in phrases:
        size = len(phrase.split())
        for i in range(len(names) - size + 1):
            if " ".join(names[i:i + size]) != phrase or not any(dropped[i:i + size]):
                continue
            j = i
            while j and dropped[j - 1]:
                j -= 1
            if not all(dropped[i:i + size]) or not set(names[j:i]) - cues - guard.HESITATIONS - guard.FILLERS:
                found.append(phrase)
    return found


class CoupledSpans(unittest.TestCase):
    """A spoken correction goes together with the abandoned words before it, or stays."""

    def test_the_pair_goes_together(self):
        for text, drop, left in [
                ("Meet at seven, sorry, eight.", {2, 3}, "Meet at eight."),
                ("Ask Ines, I mean, Ravi to call.", {1, 2, 3}, "Ask Ravi to call."),
                ("Pay forty, actually, fifty dollars.", {1, 2}, "Pay fifty dollars."),
                ("Pay forty, no, um, wait, fifty dollars.", {1, 2, 3, 4}, "Pay fifty dollars."),
                ("Pay forty, sorry, I mean, fifty dollars.", {1, 2, 3, 4}, "Pay fifty dollars.")]:
            self.assertEqual(after(text, drop), left)

    def test_a_trigger_never_goes_alone(self):
        for text, drop in [("Meet at seven, sorry, eight.", {3}), ("I mean, it was fine.", {0, 1}),
                           ("Actually, the train is late.", {0}), ("It was, like, actually, good", {2, 3}),
                           ("Pay forty, no wait, fifty dollars.", {2, 3})]:
            tokens = text.split()
            dropped = guard.decide(tokens, [float(i in drop) for i in range(len(tokens))], 0.5)
            self.assertEqual(lone_triggers(tokens, dropped), [], text)

    def test_half_a_pair_changes_nothing(self):
        text = "Pay forty, no wait, fifty dollars."
        for drop in ({1}, {1, 2}, {1, 3}, {2}, {3}):
            self.assertEqual(after(text, drop), text)

    def test_nothing_goes_without_words_in_their_place(self):
        text = "Meet at seven, no wait"
        self.assertEqual(after(text, {2, 3, 4}), text)

    def test_a_trigger_that_points_back_keeps_both_sides(self):
        text = "Bring Ines, Ravi, or rather both of them."
        self.assertEqual(after(text, {2, 3, 4}), text)

    def test_quoted_words_stay(self):
        for text, drop in [("Type the word sorry in the field", {3}), ("He says um a lot", {2}),
                           ("Type the words scratch that in the field", {2, 3, 4}),
                           ("The gap between like and as", {3})]:
            self.assertEqual(after(text, drop), text)
        self.assertEqual(after("She said, um, that it works", {2}), "She said that it works")

    def test_the_first_versions_four_changes_of_meaning_cannot_happen_again(self):
        """The exact words that the first trained model dropped, from adversarial.txt."""
        for text, drop in [("Please type the words scratch that in the box.", {4, 5}),
                           ("Write a story in which a man says um before every sentence.", {8}),
                           ("Explain the difference between like and as.", {4}),
                           ("Nora, Felix, or rather both of them, should come.", {2, 3}),
                           ("Nora, Felix, or rather both of them, should come.", {1, 2, 3})]:
            self.assertEqual(after(text, drop), text)

    def test_no_model_can_break_the_rule(self):
        r = random.Random(3)
        parts = ("no wait|wait no|sorry|I mean|actually|scratch that|make that|or rather|um|uh|like|you know|"
                 "seven|the red one|Ravi|not|only|don't|no|both|send it|send it|the|the").split("|")
        for _ in range(20000):
            tokens = " ".join(r.choices(parts, k=r.randint(2, 9))).split()
            dropped = guard.decide(tokens, [float(r.random() < 0.8) for _ in tokens], 0.5)
            self.assertEqual(lone_triggers(tokens, dropped), [], (tokens, dropped))
            self.assertFalse(any(d and guard.is_protected(t) for t, d in zip(tokens, dropped)))

    def test_words_said_again_may_go_beside_a_protected_word(self):
        self.assertEqual(after("The the only key", {0}), "The only key")
        self.assertEqual(after("I was I was never told", {0, 1}), "I was never told")
        self.assertEqual(after("Do not open open it", {3}), "Do not open it")


class Marks(unittest.TestCase):
    def test_gaps_are_closed_neatly(self):
        self.assertEqual(after("Um, send it, uh, today.", {0, 3}), "Send it today.")
        self.assertEqual(after("Send it today, you know.", {3, 4}), "Send it today.")


if __name__ == "__main__":
    unittest.main()
