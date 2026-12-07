"""Test: the fuzzer's driver (tests/fuzz/README.md), without running a program: how it undoes
chibi-scheme's known departures in its stdout, which differences the minimiser takes for drift, and
how a campaign's shards split the programs (plan.md M14-12)."""

import os
import unittest
from unittest import mock

import fuzz
import smoke


class NormalizeChibi(unittest.TestCase):
    """fuzz.normalize_chibi: chibi-scheme's notation rewritten to ours, but only in its data."""

    def test_the_departures_are_undone(self):
        self.assertEqual(fuzz.normalize_chibi('1e+21 -2e-07\n'), '1.0e+21 -2.0e-07\n')
        self.assertEqual(fuzz.normalize_chibi('(-1/-4611686018427387904)\n'), '(-1/4611686018427387904)\n')
        self.assertEqual(fuzz.normalize_chibi('#u8(#x28 #xA4)\n'), '#u8(40 164)\n')

    def test_strings_are_left_alone(self):
        # The campaign's seed 1004 wrote the string "-7/-1": it is no ratio.
        for text in ('"-7/-1"\n', '"1e+21"\n', '"#u8(#x28)"\n', '("a\\"-7/-1" . "\\\\")\n'):
            self.assertEqual(fuzz.normalize_chibi(text), text)

    def test_symbols_and_characters_are_left_alone(self):
        self.assertEqual(fuzz.normalize_chibi('|1e+21|\n'), '|1e+21|\n')
        # A character `"` or `|` doesn't start a string or a symbol.
        self.assertEqual(fuzz.normalize_chibi('(#\\" 1e+21 #\\| -1/-4611686018427387904)\n'),
                         '(#\\" 1.0e+21 #\\| -1/4611686018427387904)\n')


class Minimiser(unittest.TestCase):
    """fuzz.only_zero_exactness: the difference a constant 0 in place of a flonum makes, which R7RS
    leaves open (an exact 0 times a flonum), so a smaller program with only it has drifted."""

    def test_an_inexact_zero_for_an_exact_one(self):
        self.assertTrue(fuzz.only_zero_exactness('0\n(1 0)\n', '-0.0\n(1 0.0)\n'))

    def test_other_differences(self):
        self.assertFalse(fuzz.only_zero_exactness('0\n', '0\n'))
        self.assertFalse(fuzz.only_zero_exactness('10\n', '10.0\n'))
        self.assertFalse(fuzz.only_zero_exactness('725.7\n', '+nan.0\n'))
        self.assertFalse(fuzz.only_zero_exactness('0\n', '0.05\n'))
        self.assertFalse(fuzz.only_zero_exactness('0 1\n', '0.0 2\n'))


class Shards(unittest.TestCase):
    """smoke.shard: a campaign test's shards run whole files, every program once."""

    def split(self, start, count, batch, total):
        ranges = []
        for index in range(total):
            env = {'TEST_TOTAL_SHARDS': str(total), 'TEST_SHARD_INDEX': str(index)}
            with mock.patch.dict(os.environ, env):
                os.environ.pop('TEST_SHARD_STATUS_FILE', None)
                ranges.append(smoke.shard(start, count, batch))
        return ranges

    def test_every_program_once_in_whole_files(self):
        for start, count, batch, total in ((0, 10000, 10, 20), (0, 10000, 10, 40), (5, 95, 10, 3), (0, 7, 10, 1)):
            ranges = self.split(start, count, batch, total)
            programs = [p for s, n in ranges for p in range(s, s + n)]
            self.assertEqual(programs, list(range(start, start + count)), (start, count, batch, total))
            for s, n in ranges[:-1]:
                self.assertEqual((s - start) % batch, 0)
                self.assertEqual(n % batch, 0)

    def test_the_campaigns_shards(self):
        self.assertEqual(self.split(0, 10000, 10, 20)[11], (5500, 500))
        self.assertEqual(self.split(0, 10000, 10, 40)[39], (9750, 250))

    def test_unsharded(self):
        with mock.patch.dict(os.environ, {}):
            for name in ('TEST_TOTAL_SHARDS', 'TEST_SHARD_INDEX', 'TEST_SHARD_STATUS_FILE'):
                os.environ.pop(name, None)
            self.assertEqual(smoke.shard(300, 25, 10), (300, 25))


if __name__ == '__main__':
    unittest.main()
