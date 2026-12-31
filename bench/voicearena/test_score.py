"""Checks for the three numbers, and for the things that must never be forgiven.

    python3 bench/voicearena/test_score.py

The adversarial cases at the top are the ones that decide a Zero Edit Rate: a
final full stop, a capital letter, "four thousand" against "4,000", a CRLF file
against an LF one, and two spaces where one belongs. Each of them has a right
answer, and the answer is what the code must do, not what reads nicely.

Nothing here needs a speech model, so it runs anywhere Python does.
"""
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import gap  # noqa: E402
import score  # noqa: E402


class ZeroEdit(unittest.TestCase):
    """The strict measure: what `RivalScoring.swift` means by an edit."""

    def test_a_final_full_stop_counts(self):
        self.assertFalse(score.zero_edit("Send me the file", "Send me the file."))
        self.assertFalse(score.zero_edit("Send me the file.", "Send me the file"))
        self.assertTrue(score.zero_edit("Send me the file.", "Send me the file."))

    def test_a_capital_letter_counts(self):
        self.assertFalse(score.zero_edit("Send me the file.", "send me the file."))
        self.assertFalse(score.zero_edit("I'll be there.", "I'Ll be there."))

    def test_two_spaces_are_a_different_answer_but_the_swift_rule_cannot_see_them(self):
        # The headline is a character-for-character comparison, so a run of spaces
        # counts. `RivalScoring.swift` splits on whitespace first and cannot see it,
        # which is why both counts are reported.
        self.assertFalse(score.zero_edit("Send  me the file.", "Send me the file."))
        self.assertTrue(score.zero_edit_any_whitespace("Send  me the file.", "Send me the file."))

    def test_whitespace_around_the_text_does_not_count(self):
        for heard in ("  Send it now.\n", "\tSend it now.  ", "\r\nSend it now.\r\n"):
            self.assertTrue(score.zero_edit("Send it now.", heard), repr(heard))

    def test_crlf_and_lf_are_the_same_answer(self):
        # A file saved with Windows line endings is not a different answer.
        self.assertTrue(score.zero_edit("One line.\nTwo lines.", "One line.\r\nTwo lines."))
        self.assertTrue(score.zero_edit("One line.\r\nTwo lines.", "One line.\nTwo lines."))
        self.assertTrue(score.zero_edit("One line.\rTwo lines.", "One line.\nTwo lines."))

    def test_a_line_break_where_a_space_belongs_is_a_different_answer(self):
        self.assertFalse(score.zero_edit("One line. Two lines.", "One line.\r\nTwo lines."))
        self.assertTrue(score.format_only_fixable("One line. Two lines.", "One line.\r\nTwo lines."))

    def test_nothing_at_all_is_never_a_zero_edit_clip(self):
        self.assertFalse(score.zero_edit("Send it now.", ""))
        self.assertFalse(score.zero_edit("Send it now.", "   \n "))
        self.assertFalse(score.zero_edit("", ""))


class WordsOnly(unittest.TestCase):
    """The word error rate, with capital letters, punctuation and space ignored."""

    def test_case_and_punctuation_are_ignored(self):
        for heard in ("send me the file", "SEND ME THE FILE", "Send, me the file!"):
            self.assertEqual(score.words_only("Send me the file.", heard)["edits"], 0, heard)

    def test_a_number_is_the_same_word_either_way(self):
        for heard in ("4,000", "4000", "four thousand", "$4,000"):
            self.assertEqual(score.words_only("four thousand dollars", heard + " dollars")["edits"], 0, heard)

    def test_hyphens_and_spellings_are_not_mishearings(self):
        self.assertEqual(score.words_only("a hard-coded flag", "a hard coded flag")["edits"], 0)
        self.assertEqual(score.words_only("my favourite colour", "my favorite color")["edits"], 0)

    def test_a_wrong_word_counts_once(self):
        counts = score.words_only("send me the file", "send me a file")
        self.assertEqual((counts["edits"], counts["words"]), (1, 4))

    def test_a_dropped_word_counts_once(self):
        self.assertEqual(score.words_only("send me the file", "send the file")["edits"], 1)

    def test_an_empty_answer_costs_every_word(self):
        self.assertEqual(score.words_only("send me the file", "")["edits"], 4)


class FormattingEstimate(unittest.TestCase):
    """The stated rule behind "how many clips a formatter could have saved"."""

    def test_a_number_written_either_way_is_a_formatting_gap(self):
        for heard in ("4,000", "4000", "$4,000"):
            self.assertTrue(score.format_only_fixable("four thousand", heard), heard)
        self.assertTrue(score.format_only_fixable("$62,000", "sixty two thousand"))
        self.assertTrue(score.format_only_fixable("$62,000", "sixty-two thousand"))

    def test_a_date_written_either_way_is_a_formatting_gap(self):
        for heard in ("January 6th", "January sixth", "January 06"):
            self.assertTrue(score.format_only_fixable("on January 6", "on " + heard), heard)
        self.assertTrue(score.format_only_fixable("on January sixth", "on January 6"))

    def test_an_ordinal_written_either_way_is_a_formatting_gap(self):
        self.assertTrue(score.format_only_fixable("starts on the 31st", "starts on the thirty first"))
        self.assertTrue(score.format_only_fixable("starts on the 31st", "starts on the thirty-first"))

    def test_a_decimal_written_either_way_is_a_formatting_gap(self):
        self.assertTrue(score.format_only_fixable("build 4.3 shipped", "build four point three shipped"))

    def test_a_number_stuck_to_a_letter_is_a_formatting_gap(self):
        self.assertTrue(score.format_only_fixable("on the checkout v2 branch", "on the checkout v two branch"))

    def test_casing_and_marks_are_formatting_gaps(self):
        self.assertTrue(score.format_only_fixable("Send me the file.", "send me the file"))
        self.assertTrue(score.format_only_fixable("Send me the file.", "Send me the file"))
        self.assertTrue(score.format_only_fixable("Send me the file.", "Send me the file!"))
        self.assertTrue(score.format_only_fixable('She said "yes" loudly.', "She said yes loudly."))

    def test_a_missing_paragraph_break_is_a_formatting_gap(self):
        self.assertTrue(score.format_only_fixable("One line.\n\nTwo lines.", "One line. Two lines."))
        self.assertTrue(score.format_only_fixable("One line. Two lines.", "One line.\nTwo lines."))

    def test_a_misheard_word_is_not_a_formatting_gap(self):
        self.assertFalse(score.format_only_fixable("send me the file", "send me a file"))
        self.assertFalse(score.format_only_fixable("send me the file", "Send me the phone."))
        self.assertFalse(score.format_only_fixable("four thousand", "five thousand"))

    def test_an_email_spoken_out_is_not_forgiven(self):
        # It would take understanding, not a rule, to turn one into the other, so
        # the estimate leaves it out and stays on the safe side.
        self.assertFalse(score.format_only_fixable(
            "mail priya.raman@northwind.io", "mail priya dot raman at northwind dot io"))

    def test_an_exact_match_is_not_counted_twice(self):
        self.assertFalse(score.format_only_fixable("Send it now.", "Send it now."))

    def test_an_empty_answer_is_never_a_formatting_gap(self):
        self.assertFalse(score.format_only_fixable("Send it now.", ""))
        self.assertFalse(score.format_only_fixable("Send it now.", "  "))


class Causes(unittest.TestCase):
    """One named reason per failed clip, so that the counts add up to the failures."""

    def test_an_exact_clip_has_no_cause(self):
        self.assertIsNone(score.cause("Send it now.", "Send it now.", "Send it now."))

    def test_a_missing_terminal_full_stop(self):
        self.assertEqual(score.cause("Send it now.", "Send it now", "Send it now."), "missing terminal punctuation")

    def test_a_paragraph_break_in_the_wrong_place(self):
        self.assertEqual(score.cause("One.\n\nTwo.", "One. Two.", "One. Two."), "paragraph break differs")

    def test_a_number_left_as_words(self):
        self.assertEqual(score.cause("We spent $4,000.", "We spent four thousand dollars.",
                                     "We spent four thousand dollars."), "wrong words")
        self.assertEqual(score.cause("We spent $4,000.", "We spent four thousand.",
                                     "We spent four thousand."), "number not formatted")
        self.assertEqual(score.cause("We met on January 6.", "We met on January sixth.",
                                     "We met on January sixth."), "number not formatted")

    def test_a_self_correction_left_in(self):
        spoken = "Send it Tuesday, wait no, Wednesday."
        self.assertEqual(score.cause("Send it Wednesday.", "Send it Tuesday, wait no, Wednesday.", spoken),
                         "self-correction not applied")

    def test_a_retraction_phrase_alone_is_not_a_self_correction(self):
        # The person did take something back, but a word the reference wanted is
        # missing, so the fault is a lost word and not an unapplied correction.
        spoken = "Send it Tuesday, wait no, Wednesday."
        self.assertEqual(score.cause("Send it Wednesday at noon.", "Send it Wednesday, wait no.",
                                     spoken), "wrong words")

    def test_a_misheard_word(self):
        self.assertEqual(score.cause("Send me the file.", "Send me a file.", "Send me the file."), "wrong words")

    def test_a_capital_letter_alone(self):
        self.assertEqual(score.cause("Send it now.", "send it now.", "Send it now."), "other")

    def test_every_failure_gets_exactly_one_known_cause(self):
        cases = [("Send it now.", "Send it now", "Send it now."),
                 ("One.\n\nTwo.", "One. Two.", "One. Two."),
                 ("We spent $4,000.", "We spent four thousand.", "We spent four thousand."),
                 ("Send me the file.", "Send me a file.", "Send me the file."),
                 ("Send it now.", "send it now.", "Send it now.")]
        for reference, text, spoken in cases:
            names = score.cause(reference, text, spoken)
            self.assertIn(names, score.CAUSES, (reference, text))


class WordRule(unittest.TestCase):
    """The word rule must be the project's, or the figures cannot be read together."""

    def test_the_examples_of_the_accuracy_lab(self):
        self.assertEqual(score.words("WELL DON'T STOP MISTER QUILTER"),
                         score.words(" Well, don't stop, Mr. Quilter.\n"))
        self.assertEqual(score.words("1,215 men, 40 horses"), "one thousand two hundred fifteen men forty horses".split())
        self.assertEqual(score.words("a well known man"), score.words("A well-known man."))

    def test_matches_the_accuracy_lab_word_for_word(self):
        """Cross-check against bench/accuracy-lab/scoring.py when its tools are here."""
        sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "accuracy-lab"))
        try:
            import scoring as lab_scoring
        except ImportError:
            self.skipTest("the accuracy lab's scoring.py needs numpy, which is not installed here")
        examples = ["WELL DON'T STOP MISTER QUILTER", "1,215 men, 40 horses", "a well-known man",
                    "St. Louis, 3rd of May", "my favourite colour", "  spaced   out  ", "Dr. Chen paid $4,000",
                    "he said 62,000 dollars", "café naive", "the 31st"]
        for text in examples:
            self.assertEqual(score.words(text), lab_scoring.words(text), text)


class Gap(unittest.TestCase):
    """The limit of an editor that may leave words out but never reword."""

    def test_leaving_words_out_is_free_and_rewording_is_not(self):
        wanted = "send it on friday".split()
        self.assertEqual(gap.missing(wanted, "send it on thursday no wait friday".split()), 0)
        self.assertEqual(gap.missing(wanted, "send it on monday".split()), 1)
        self.assertEqual(gap.missing(wanted, "send friday".split()), 2)

    def test_a_word_nobody_said_is_noticed(self):
        said = "um i think we should wait".split()
        self.assertEqual(gap.missing("i think we should wait".split(), said), 0)
        self.assertEqual(gap.missing("i believe we should wait".split(), said), 1)

    def test_each_difference_lands_in_one_part(self):
        self.assertEqual(gap.parts("in one thousand".split(), "in ten hundred".split()), (2, 0, 0))
        self.assertEqual(gap.parts("the cat sat".split(), "the the cat sat".split()), (0, 1, 0))
        self.assertEqual(gap.parts("the cat sat".split(), "the bat sat".split()), (0, 0, 1))


if __name__ == "__main__":
    unittest.main(verbosity=2)
