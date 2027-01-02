"""Quick checks that need no model: python -m unittest test_lab"""
import unittest

import scoring
import whisper_ref as ref

T = ref.TS_BEGIN


class Scoring(unittest.TestCase):
    """The examples of the Swift tests, so that both give the same error rate."""

    def test_same_words(self):
        self.assertEqual(scoring.words("WELL DON'T STOP MISTER QUILTER"), scoring.words(" Well, don't stop, Mr. Quilter.\n"))
        self.assertEqual(scoring.words("1,215 men, 40 horses"), "one thousand two hundred fifteen men forty horses".split())
        self.assertEqual(scoring.words("a well known man"), scoring.words("A well-known man."))

    def test_each_kind_of_error_counts_once(self):
        for heard, added, dropped in (("the cat sat on a mat", 0, 0), ("the cat sat down on the mat", 1, 0), ("the cat sat on mat", 0, 1)):
            got = scoring.score("the cat sat on the mat", heard)
            self.assertEqual((got["edits"], got["added"], got["dropped"]), (1, added, dropped))

    def test_last_word(self):
        for heard, missing in (("please call me tomorrow", False), ("please call me", True), ("", True), ("please call me borrow", False),
                               ("please call me too morrow", False), ("police call me", True), ("please me tomorrow", False)):
            self.assertEqual(scoring.score("PLEASE CALL ME TOMORROW", heard)["last_missing"], missing, heard)

    def test_sign_test(self):
        self.assertAlmostEqual(scoring.sign_test(10, 0), 0.001953125)
        self.assertAlmostEqual(scoring.sign_test(1, 9), 0.021484375)
        self.assertEqual(scoring.sign_test(5, 5), 1)


class Spelling(unittest.TestCase):
    """The examples of the Swift tests about British and American spellings."""

    def test_a_spelling_is_not_a_hearing_error(self):
        for truth, heard in (("the favour of colour", "the favor of color"),
                             ("the favor of color", "the favour of colour")):
            got = scoring.score(truth, heard)
            self.assertEqual((got["edits"], got["plain"]), (0, 2))

    def test_a_spelling_pair_does_not_hide_a_real_mistake(self):
        self.assertEqual(scoring.score("a favourite harbour", "a favourite arbour")["edits"], 1)

    def test_the_list_is_read(self):
        # A list that failed to load would change every figure quietly.
        self.assertGreater(len(scoring.SPELLING_VARIANTS), 1500)
        self.assertEqual(scoring.SPELLING_VARIANTS["colour"], "color")


class Kinds(unittest.TestCase):
    """Spelling, names and mistakes: three buckets that add up to the old rule."""

    ENGLISH = {"the", "favour", "of", "house", "sat", "on", "mat", "a"}

    def test_the_buckets_add_up_to_the_old_rule(self):
        for truth, heard in (("the favour of colour", "the favor of colour"),
                             ("the mat", "the rug"),
                             ("I met Quilter", "I met the quilter"),
                             ("a house", "")):
            got = scoring.score(truth, heard, self.ENGLISH)
            self.assertEqual(sum(got["kinds"].values()), got["plain"], (truth, heard, got))

    def test_each_kind_lands_in_its_bucket(self):
        self.assertEqual(scoring.score("the favour", "the favor", self.ENGLISH)["kinds"]["spelling"], 1)
        self.assertEqual(scoring.score("the quilter sat", "the qualter sat", self.ENGLISH)["kinds"]["name"], 1)
        self.assertEqual(scoring.score("the mat", "the rug", self.ENGLISH)["kinds"]["mistake"], 1)

    def test_an_added_word_is_a_mistake(self):
        got = scoring.score("the mat", "the red mat", self.ENGLISH)
        self.assertEqual((got["kinds"]["mistake"], got["kinds"]["name"]), (1, 0))

    def test_a_possessive_is_judged_by_its_word(self):
        self.assertTrue(scoring.is_name("albert's", self.ENGLISH))
        self.assertFalse(scoring.is_name("don't", self.ENGLISH))

    def test_without_a_word_list_nothing_is_a_name(self):
        self.assertEqual(scoring.score("the quilter sat", "the qualter sat")["kinds"]["name"], 0)


class Windows(unittest.TestCase):
    def test_two_pieces_continue_after_the_last_full_one(self):
        pieces, move = ref.apply_window([T, 5, T + 100, T + 100, 6, T + 200, T + 200], -0.1, 0, 3000)
        self.assertEqual((len(pieces), move), (2, 400))

    def test_a_single_end_uses_the_whole_window(self):
        self.assertEqual(ref.apply_window([T, 5, T + 100], -0.1, 0, 900)[1], 900)

    def test_silence_is_skipped(self):
        self.assertEqual(ref.apply_window([T, 5, T + 100], -1.5, 0.7, 900), ([], 900))

    def test_no_sentence_starts_after_the_sound(self):
        last = ref.Options(stop=0.3).last_start(1000)
        self.assertEqual(last, T + 485)
        self.assertEqual(ref.next_ranges([T, 5, T + 490], last), (ref.EOT, T, T + 490, T + 490))
        self.assertEqual(ref.next_ranges([T, 5, T + 400], last), (ref.EOT, T, T + 400, last))
        self.assertEqual(ref.next_ranges([T, 5, T + 400]), (ref.EOT, T, T + 400, ref.N_VOCAB))

    def test_window_length(self):
        self.assertEqual(ref.Options().context(150), 1500)
        self.assertEqual(ref.Options(margin=1).context(150), 125)
        self.assertEqual(ref.Options(margin=1, least=5).context(150), 250)
        self.assertEqual(ref.Options(margin=1, step=64).context(150), 128)
        self.assertEqual(ref.Options(margin=5).context(3000), 1500)


class RealSound(unittest.TestCase):
    """Only the sound is encoded. The engine has the same numbers (encoder.blood, encoder_tests.blood)."""

    def test_how_much_is_encoded(self):
        real = ref.Options(real=True)
        self.assertEqual([real.context(n) for n in (1, 150, 501, 2984, 3000)], [16, 83, 259, 1500, 1500])

    def test_silence_is_the_same_after_every_recording(self):
        for peak in (2.0, 1.5, -0.5, -10.0):
            shift = min(ref.PEAK - peak, ref.MOST_GAIN)
            self.assertEqual((max(-100 + shift, ref.PEAK - 8) + 4) / 4, ref.SILENCE)


class LargeV3(unittest.TestCase):
    """The multilingual layout must follow the same rules, only with its own numbers."""

    def test_the_layout_adds_up(self):
        v3 = ref.LARGE_V3
        # 30 seconds in steps of 20 ms, both ends included, are the last pieces of the vocabulary.
        self.assertEqual(v3.size - v3.ts_begin, ref.N_VOCAB - ref.TS_BEGIN)
        self.assertEqual(v3.start[0], v3.sot)
        self.assertTrue(all(v3.eot < piece < v3.ts_begin for piece in v3.start))

    def test_the_same_rules_apply(self):
        for sampled in ([], [0], [0, 5], [0, 5, 400], [0, 5, 400, 400]):
            english = [T + s if i != 1 else 5 for i, s in enumerate(sampled)]
            v3 = [ref.LARGE_V3.ts_begin + s if i != 1 else 5 for i, s in enumerate(sampled)]
            names = {ref.TS_BEGIN: "begin", ref.EOT: "end", ref.N_VOCAB: "size", 0: 0}
            others = {ref.LARGE_V3.ts_begin: "begin", ref.LARGE_V3.eot: "end", ref.LARGE_V3.size: "size", 0: 0}
            self.assertEqual([names.get(x, x - ref.TS_BEGIN) for x in ref.next_ranges(english)],
                             [others.get(x, x - ref.LARGE_V3.ts_begin) for x in ref.next_ranges(v3, None, ref.LARGE_V3)])

if __name__ == "__main__":
    unittest.main()
