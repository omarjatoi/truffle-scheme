"""Test: bench-report's rounds and re-runs (bench/README.md "Comparative report", plan.md M17-13).
_run_rounds runs our implementations' programs in interleaved rounds and the others once, and runs
again a run of ours during which the 1-minute load passed 10, up to a limit; _combined gives each
time's median; the report's Conditions say how many runs were re-run. Fake runs and loads: no
benchmark runs."""

import contextlib
import io
import os
import tempfile
import unittest

import bench

QUIET = {'start': 2.0, 'min': 2.0, 'max': 3.0, 'end': 2.5}
LOUD = {'start': 9.0, 'min': 9.0, 'max': 12.5, 'end': 11.0}


def impls(*keys):
    return [next(impl for impl in bench._IMPLEMENTATIONS if impl.key == key) for key in keys]


class FakeRuns:
    """A run that records (implementation, program, round) and returns the result `results` gives
    for its attempt, by default a quiet one taking 1 s: results[(key, program, round)] is a list of
    (seconds or a status, load), one per attempt, the last repeated."""

    def __init__(self, results=None):
        self.results = results or {}
        self.calls = []

    def __call__(self, impl, program, round_index):
        key = (impl.key, program, round_index)
        attempt = sum(1 for call in self.calls if call == key)
        self.calls.append(key)
        script = self.results.get(key, [(1.0, QUIET)])
        seconds, load = script[min(attempt, len(script) - 1)]
        if isinstance(seconds, str):
            return {'status': seconds, 'times': [], 'load': dict(load), 'count': 1}
        return {'status': 'ok', 'times': [seconds, seconds / 2], 'count': 1, 'seconds': seconds,
                'steady_seconds': seconds / 2, 'rss_mb': 100.0 + round_index, 'load': dict(load)}


class Schedule(unittest.TestCase):

    def test_interleaving_order(self):
        # The first round rotates over every implementation from one program to the next, as
        # bench-report always has; later rounds run ours alone, rotated one further each round.
        runs = FakeRuns()
        result = bench._run_rounds(['a', 'b'], impls('jit', 'native', 'chez'), 3, 3, runs)
        # A program's results are in the order they first ran, as the report's were.
        self.assertEqual(list(result['b']), ['native', 'chez', 'jit'])
        self.assertEqual(runs.calls, [
            ('jit', 'a', 0), ('native', 'a', 0), ('chez', 'a', 0),
            ('native', 'b', 0), ('chez', 'b', 0), ('jit', 'b', 0),
            ('native', 'a', 1), ('jit', 'a', 1),
            ('jit', 'b', 1), ('native', 'b', 1),
            ('jit', 'a', 2), ('native', 'a', 2),
            ('native', 'b', 2), ('jit', 'b', 2)])

    def test_done_after_each_program_in_each_round(self):
        seen = []
        bench._run_rounds(['a', 'b'], impls('jit'), 2, 0, FakeRuns(),
                          lambda program, runs: seen.append((program, len(runs[program]['jit']))))
        self.assertEqual(seen, [('a', 1), ('b', 1), ('a', 2), ('b', 2)])

    def test_a_loud_run_is_run_again(self):
        runs = FakeRuns({('jit', 'a', 1): [(5.0, LOUD), (1.2, QUIET)], ('chez', 'a', 0): [(0.5, LOUD)]})
        result = bench._run_rounds(['a'], impls('jit', 'chez'), 3, 3, runs)
        # At once, before the next implementation; the others' runs are never run again.
        self.assertEqual(runs.calls, [('jit', 'a', 0), ('chez', 'a', 0), ('jit', 'a', 1), ('jit', 'a', 1), ('jit', 'a', 2)])
        jit = bench._combined(result['a']['jit'])
        self.assertEqual(jit['round_seconds'], [1.0, 1.2, 1.0])  # the re-run counts, not the loud run
        self.assertEqual(jit['seconds'], 1.0)
        self.assertEqual((jit['rounds'], jit['rerun'], jit['reruns'], jit['unquiet']), (3, 1, 1, 0))
        self.assertEqual(jit['load']['max'], QUIET['max'])
        self.assertIs(bench._combined(result['a']['chez']), result['a']['chez'][0][0])

    def test_the_limit_reached(self):
        runs = FakeRuns({('jit', 'a', 0): [(2.0, LOUD)]})
        result = bench._run_rounds(['a'], impls('jit'), 2, 2, runs)
        self.assertEqual(runs.calls, [('jit', 'a', 0)] * 3 + [('jit', 'a', 1)])
        jit = bench._combined(result['a']['jit'])
        self.assertEqual((jit['rounds'], jit['rerun'], jit['reruns'], jit['unquiet']), (2, 1, 2, 1))
        self.assertEqual(jit['load']['max'], LOUD['max'])  # so the Time table marks it

    def test_no_reruns(self):
        runs = FakeRuns({('jit', 'a', 0): [(2.0, LOUD)]})
        bench._run_rounds(['a'], impls('jit'), 2, 0, runs)
        self.assertEqual(runs.calls, [('jit', 'a', 0), ('jit', 'a', 1)])

    def test_a_failure_ends_its_rounds(self):
        runs = FakeRuns({('jit', 'a', 1): [('timeout', QUIET)]})
        result = bench._run_rounds(['a'], impls('jit', 'native'), 3, 3, runs)
        self.assertEqual(runs.calls, [('jit', 'a', 0), ('native', 'a', 0), ('native', 'a', 1), ('jit', 'a', 1), ('native', 'a', 2)])
        jit = bench._combined(result['a']['jit'])
        self.assertEqual(jit['status'], 'timeout')
        self.assertNotIn('seconds', jit)


class Median(unittest.TestCase):

    def rounds(self, seconds):
        runs = FakeRuns({('jit', 'a', r): [(s, QUIET)] for r, s in enumerate(seconds)})
        return bench._combined(bench._run_rounds(['a'], impls('jit'), len(seconds), 3, runs)['a']['jit'])

    def test_an_odd_number_of_rounds(self):
        result = self.rounds([3.0, 1.0, 2.0])
        self.assertEqual(result['seconds'], 2.0)
        self.assertEqual(result['steady_seconds'], 1.0)
        self.assertEqual(result['rss_mb'], 100.0)  # the first round's memory

    def test_an_even_number_of_rounds(self):
        result = self.rounds([4.0, 1.0, 3.0, 2.0])
        self.assertEqual(result['seconds'], 2.5)
        self.assertEqual(result['steady_seconds'], 1.25)

    def test_one_round(self):
        runs = FakeRuns()
        result = bench._run_rounds(['a'], impls('jit'), 1, 0, runs)['a']['jit']
        self.assertIs(bench._combined(result), result[0][0])


def report(results, **options):
    return {'generated': '2026-12-23 10:00 UTC', 'command': 'bench-report', 'host': 'test', 'note': '', 'commit': 'abc',
            'scale': 0.1, 'interpreter_scale': 0.1, 'jit_iterations': 2, 'timeout': 300, 'minutes': 1.0,
            'load': {'start': 3.0, 'max': 12.5, 'end': 4.0}, **options,
            'implementations': {'jit': {'title': 'Ours, JIT', 'version': 'test', 'command': 'java', 'notes': []},
                                'chez': {'title': 'Chez', 'version': 'test', 'command': 'scheme', 'notes': []}},
            'programs': {program: {'count': 1, 'program_count': 10, 'results': rs,
                                   'load': bench._merged_load([r['load'] for r in rs.values()])}
                         for program, rs in results.items()}}


def render(report):
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, 'benchmarks.md')
        bench._write_report_markdown(report, path)
        with open(path, encoding='utf-8') as f:
            return f.read()


def combined(rounds, reruns, results=None):
    runs = bench._run_rounds(['a', 'b'], impls('jit', 'chez'), rounds, reruns, FakeRuns(results))
    return {program: {key: bench._combined(r) for key, r in by_key.items()} for program, by_key in runs.items()}


class Report(unittest.TestCase):

    def test_one_round_as_before(self):
        # One round, no re-run: each result is the run's, and the report has no word of rounds.
        text = render(report(combined(1, 0)))
        self.assertNotIn('Ours:', text)
        self.assertNotIn('re-run', text)
        self.assertIn('| a | 1 | **1.00 (1.0)** | 0.50 (0.5) | **1.00 (1.0)** | 2–3 |', text)

    def test_conditions_say_how_many_were_rerun(self):
        loud = {('jit', 'a', 1): [(5.0, LOUD), (1.0, QUIET)], ('jit', 'b', 2): [(5.0, LOUD)]}
        text = render(report(combined(3, 2, loud), rounds=3, reruns=2))
        self.assertIn('- Ours: 3 rounds, interleaved:', text)
        self.assertIn('up to 2 times: 2 of 6 runs were re-run (3 re-runs in all), and 1 never got a quiet run', text)
        # b's third round never got a quiet run: its median time is marked.
        self.assertIn('| b | 1 | **1.00‡ (1.0)** | 0.50‡ (0.5) | **1.00 (1.0)** | 2–12.5 |', text)

    def test_no_reruns(self):
        text = render(report(combined(2, 0), rounds=2, reruns=0))
        self.assertIn('- Ours: 2 rounds, interleaved:', text)
        self.assertIn('No run was run again when the 1-minute load passed 10 during it (`--reruns 0`).', text)


class Options(unittest.TestCase):

    def fails(self, args):
        with contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit):
            bench.r7rs_bench_report(args)
        return err.getvalue()

    def test_errors(self):
        self.assertIn('--rounds must be at least 1', self.fails(['--rounds', '0']))
        self.assertIn('--reruns at least 0', self.fails(['--reruns', '-1']))
        self.assertIn('none is selected', self.fails(['--rounds', '3', '--implementations', 'chez,racket']))
        self.assertIn('none is selected', self.fails(['--reruns', '2', '--implementations', 'chez']))
        self.assertIn('--render-only does not', self.fails(['--render-only', '--rounds', '3']))


if __name__ == '__main__':
    unittest.main()
