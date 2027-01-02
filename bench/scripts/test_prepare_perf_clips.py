"""Checks the derived sets: python3 bench/scripts/test_prepare_perf_clips.py"""
import array
import math
import unittest

import prepare_perf_clips as clips


def tone(count, size, speed):
    return array.array("h", [int(size * math.sin(index * speed)) for index in range(count)])


class DerivedSets(unittest.TestCase):
    def test_noise_has_the_promised_strength(self):
        speech, noise = tone(16_000, 8_000, 0.1), tone(40_000, 900, 0.37)
        for name, decibels in (("noise10", 10), ("noise5", 5)):
            mixed = clips.add_noise(speech, noise, "clip", clips.NOISE_RATIOS[name])
            added = [m - s for m, s in zip(mixed, speech)]
            self.assertAlmostEqual(10 * math.log10(clips.power(speech) / clips.power(added)), decibels, delta=0.1)

    def test_only_the_last_word_gets_quieter(self):
        speech, start = tone(16_000, 8_000, 0.1), 12_000
        for name, decibels in (("quiet12", 12), ("quiet20", 20)):
            result = clips.quieten_end(speech, start, clips.QUIET_GAINS[name])
            self.assertEqual(result[:start - clips.RAMP], speech[:start - clips.RAMP])
            change = 10 * math.log10(clips.power(speech[start:]) / clips.power(result[start:]))
            self.assertAlmostEqual(change, decibels, delta=0.1)

    def test_a_cut_through_a_word_is_refused(self):
        word, pause = tone(20_000, 8_000, 0.1), array.array("h", [3, -3] * 600)
        self.assertTrue(clips.has_quiet_edges(pause + word + pause))
        self.assertFalse(clips.has_quiet_edges(pause + word))

    def test_a_pause_adds_silence_and_changes_no_sound(self):
        hiss = array.array("h", [3, -3, 2, -2] * 800)
        first, second = tone(16_000, 8_000, 0.1) + hiss, tone(8_000, 8_000, 0.2)
        joined = clips.with_pause(first, second)
        pause = joined[len(first):-len(second)]
        self.assertEqual((joined[:len(first)], joined[-len(second):]), (first, second))
        self.assertEqual(len(pause), 9_600)
        self.assertLessEqual(max(map(abs, pause)), 3)

    def test_bursts_need_a_pause_on_both_sides(self):
        def timing(last_pause):
            words = [("", 0.0, 0.3), ("A", 0.3, 0.6), ("B", 0.6, 0.9), ("C", 0.9, 1.2), ("D", 1.2, 1.6)]
            return words + [("", 1.6, 1.6 + last_pause), ("E", 1.6 + last_pause, 2.0)]
        found = list(clips.burst_candidates("1-2-3", timing(0.2)))
        self.assertEqual([burst["transcript"] for burst in found], ["A B C D"])
        self.assertEqual((found[0]["start"], found[0]["end"]), (3200, 27200))
        self.assertEqual(list(clips.burst_candidates("1-2-3", timing(0.05))), [])


if __name__ == "__main__":
    unittest.main()
