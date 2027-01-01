"""Checks for the accuracy limit and the cleanup guard. Every sentence here is invented.

    python3 bench/voicearena/test_ceiling.py
"""
import unittest

import ceiling
import cleanup_eval
import score


def left(wanted, given, strict=True, forms=True):
    wanted, given = score.words(wanted), score.words(given)
    allowed = ceiling.strictly_deletable(given) if strict else [True] * len(given)
    return ceiling.cost(wanted, given, allowed, forms=forms)


class Limit(unittest.TestCase):
    def test_numbers_and_symbols_are_only_writing(self):
        for wanted, given in [("in 1905", "in nineteen oh five"), ("$45", "forty five dollars"),
                              ("1,200 units", "twelve hundred units"), ("open config.yaml", "open config dot yaml"),
                              ("dana.lee@example.com", "dana dot lee at example dot com"), ("the setup", "the set up")]:
            self.assertEqual(left(wanted, given), 0, given)

    def test_a_different_number_is_still_wrong(self):
        self.assertGreater(left("in 1906", "in nineteen oh five"), 0)

    def test_a_misheard_word_cannot_be_fixed(self):
        self.assertEqual(left("ask Dana today", "ask Donna today", strict=False), 1)

    def test_strict_only_drops_what_the_rules_name(self):
        self.assertEqual(left("on Friday", "on Tuesday no wait Friday"), 0)
        self.assertEqual(left("send it", "send it over quickly"), 2)
        self.assertEqual(left("send it", "send it over quickly", strict=False), 0)


SOUNDS = {"mark": {"M AA R K"}, "marc": {"M AA R K"}, "mike": {"M AY K"}, "tail": {"T EY L"}, "tale": {"T EY L"},
          "scale": {"S K EY L"}, "tailscale": {"T EY L S K EY L"}, "see": {"S IY"}, "sea": {"S IY"}}


class OwnersRules(unittest.TestCase):
    def left(self, wanted, given, known=None, **options):
        reference, wanted, given = wanted, score.words(wanted), score.words(given)
        known = ceiling.names_in(reference) if known is None else known
        kept = ceiling.meaning_kept(given, ceiling.strictly_deletable(given))
        swaps = ceiling.sound_alikes(wanted, given, SOUNDS, known, **options)
        return ceiling.cost(wanted, given, kept, forms=True, swaps=swaps)

    def test_an_exact_sound_alike_may_be_swapped(self):
        self.assertEqual(self.left("ask Marc today", "ask Mark today"), 0)
        self.assertEqual(self.left("open Tailscale now", "open tale scale now"), 0)

    def test_only_when_the_word_is_known_to_the_app(self):
        self.assertEqual(self.left("ask Marc today", "ask Mark today", known=set()), 1)
        self.assertEqual(self.left("we see it", "we sea it"), 1)
        self.assertEqual(self.left("we see it", "we sea it", known={"see"}), 0)

    def test_almost_alike_is_not_alike(self):
        self.assertEqual(self.left("ask Mike today", "ask Mark today"), 1)

    def test_a_word_of_unknown_sound_only_counts_as_unproven(self):
        self.assertEqual(self.left("ask Zorblat today", "ask Zorblatt today"), 1)
        self.assertEqual(self.left("ask Zorblat today", "ask Zorblatt today", unproven=True), 0)

    def test_words_that_carry_the_meaning_stay(self):
        self.assertEqual(self.left("ship it Friday", "ship it not no wait Friday"), 1)
        self.assertEqual(self.left("no reason", "no no reason"), 1)
        self.assertEqual(self.left("on Friday", "on Tuesday no wait Friday"), 0)

    def test_names_are_told_from_sentence_starts(self):
        self.assertEqual(ceiling.names_in("Please ask Marc. Then I open camelCase."), {"marc", "camelcase"})


class Guard(unittest.TestCase):
    def test_undoes_new_and_changed_words(self):
        before = "please ask Donna about the draft"
        self.assertEqual(cleanup_eval.guard(before, "Please kindly ask Dana about the draft.", False),
                         "Please ask Donna about the draft.")

    def test_never_drops_a_not(self):
        for before, after in [("we should not ship it", "We should ship it."), ("I don't agree", "I agree."),
                              ("there is no reason to wait", "There is reason to wait.")]:
            for strict in (True, False):
                kept = cleanup_eval.guard(before, after, strict).split()
                self.assertTrue(any(map(cleanup_eval.is_negation, kept)), before)

    def test_throws_away_an_answer(self):
        before = "explain what a tide is"
        self.assertEqual(cleanup_eval.guard(before, "A tide is the rise and fall of the sea.", False), before)

    def test_keeps_good_edits(self):
        self.assertEqual(cleanup_eval.guard("um meet on Tuesday no wait Friday at nineteen oh five",
                                            "Meet on Friday at 1905.", True), "Meet on Friday at 1905.")


if __name__ == "__main__":
    unittest.main()
