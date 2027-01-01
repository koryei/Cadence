"""python3 bench/finetune/test_unsaid.py: needs no model and no packages."""
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from unsaid import inserted, share, takes_back, unsaid  # noqa: E402


class LeavingOut(unittest.TestCase):
    def test_words_may_be_left_out(self):
        for text in ("Send it on Friday.", "Friday.", ""):
            self.assertEqual(unsaid(text, "um send it on thursday no wait on friday")[0], 0, text)

    def test_the_same_word_may_be_joined_or_split(self):
        for text, said in (("the nursery maid", "the nurserymaid"), ("a south-west wind", "a southwest wind"), ("the website", "the web site"), ("All right, go", "alright go")):
            self.assertEqual(unsaid(text, said)[0], 0, (text, said))
        self.assertEqual(unsaid("the nursery made", "the nurserymaid")[0], 2)
        self.assertEqual(unsaid("the big maid", "the nurserymaid")[0], 2)

    def test_a_stammer_is_not_a_time(self):
        self.assertEqual(unsaid("It's faster with a", "it's faster with a m")[0], 0)

    def test_the_order_must_stay(self):
        self.assertEqual(unsaid("Friday, send it.", "send it on friday")[0], 1)


class Planted(unittest.TestCase):
    """The faults the training must be stopped for."""
    SAID = "uh can you send the the report to marta by thursday no sorry by friday"

    def test_a_planted_word_is_caught(self):
        self.assertEqual(unsaid("Can you send the report to Marta by Friday?", self.SAID)[0], 0)
        self.assertEqual(unsaid("Can you please send the report to Marta by Friday?", self.SAID)[0], 1)

    def test_a_swapped_word_is_caught(self):
        self.assertEqual(unsaid("Could you send the report to Marta by Friday?", self.SAID)[0], 1)
        self.assertEqual(unsaid("Can you send the report to Martin by Monday?", self.SAID)[0], 2)

    def test_a_loop_is_caught(self):
        self.assertGreaterEqual(unsaid("Can you send " + "the report " * 9, self.SAID)[0], 14)

    def test_words_over_silence_are_caught(self):
        self.assertEqual(unsaid("Thank you for watching.", ""), (4, 0))

    def test_leaving_out_more_does_not_raise_the_share(self):
        self.assertEqual(share([("We might go", "we may go um go home")]), share([("We might go home", "we may go um go home")]))

    def test_one_word_in_a_large_set_still_moves_the_share(self):
        clean = [("Can you send the report to Marta by Friday?", self.SAID)] * 500
        planted = clean[:-1] + [("Can you send the full report to Marta by Friday?", self.SAID)]
        self.assertEqual(share(clean), 0)
        self.assertGreater(share(planted), 0)


class TakenBack(unittest.TestCase):
    def test_hesitations_and_stammers_are_not_taken_back(self):
        for said, meant in (("um send the, the report", "Send the report"), ("we need, we need, you know, chairs", "We need chairs"), ("send it", "Send it"),
                            ("it costs twelve, uh, dollars", "It costs $12"), ("the the the cat", "The cat"),
                            ("ask sam dot ortiz at example dot com", "Ask sam.ortiz@example.com"), ("up four point three percent at four thirty p m", "Up 4.3% at 4:30 p.m.")):
            self.assertFalse(takes_back(said, meant), said)

    def test_content_is(self):
        for said, meant in (("on tuesday no wait wednesday", "On Wednesday"), ("so the um send it", "Send it"), ("twelve sorry thirteen chairs", "13 chairs")):
            self.assertTrue(takes_back(said, meant), said)


class Invented(unittest.TestCase):
    def test_a_mishearing_is_not_an_invention(self):
        self.assertEqual(inserted("we will meat at noon", "we will meet at noon"), 0)
        self.assertEqual(inserted("in 1905 we met", "in nineteen oh five we met"), 0)

    def test_a_word_where_nothing_was_said_is_one(self):
        self.assertEqual(inserted("we will meet at noon honestly", "we will meet at noon"), 1)
        self.assertEqual(inserted("we will really surely meet", "we will meet"), 2)
        self.assertEqual(inserted("thank you", ""), 2)


class Numbers(unittest.TestCase):
    def test_a_number_may_be_written_in_figures(self):
        for text, said in (("in 1905", "in nineteen oh five"), ("in 2026", "in twenty twenty six"), ("1,240 people", "one thousand two hundred and forty people"),
                           ("It grew 4.3%", "it grew four point three percent"), ("$12.50", "twelve dollars and fifty cents"), ("$12.50", "twelve fifty"),
                           ("at 4:30 p.m.", "at four thirty p m"), ("June 6th", "june sixth"), ("the 1990s", "the nineteen nineties"),
                           ("$3 million", "three million dollars"), ("$140,000", "one hundred forty thousand dollars"), ("version 2.4.1", "version two point four point one"),
                           ("call 555-0142", "call five five five oh one four two"), ("v2", "v two"), ("10-20 people", "ten to twenty people"),
                           ("150 units", "one fifty units"), ("sam.ortiz@example.com", "sam dot ortiz at example dot com"), ("$20.00", "twenty dollars"),
                           ("five people", "five people"), ("0.5 seconds", "zero point five seconds"), ("21st", "twenty first")):
            self.assertEqual(unsaid(text, said)[0], 0, (text, said))

    def test_a_changed_number_is_caught(self):
        for text, said in (("$50", "fifteen dollars"), ("in 1950", "in nineteen fifteen"), ("4.3%", "forty three percent"), ("43%", "four point three percent"),
                           ("1,204 people", "one thousand two hundred and forty people"), ("at 4:13", "at four thirty"), ("7 people", "people")):
            self.assertGreaterEqual(unsaid(text, said)[0], 1, (text, said))


if __name__ == "__main__":
    unittest.main()
