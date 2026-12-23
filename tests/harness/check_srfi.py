"""Tests of the SRFIs' tests (design.md D21, "How the tests run"): docs/srfi.md's generated block
says what the SRFI targets check (`status FILE`); every SRFI's tests pass through the native
launcher (`native FILE`); and harness.py's runner judges the runner's fixtures
(tests/srfi-ours/fixtures) as tests/driver's SrfiRunner expects Srfi to (`runner`)."""

import argparse
import os
import sys
from os.path import join

import harness
from harness import Runtime, check, log, rlocation

# Each fixture SRFI, and a line its problems must have ("" for none: it passes), as SrfiRunner.java has them.
_FIXTURES = {
    9001: '',
    9002: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    unlisted failure",
    9003: 'these tests pass, but tests/srfi/README.md lists them as exceptions',
    9004: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    program.sps",
    9005: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    a failing SRFI 64 test",
    9006: "short.scm: ran 2 tests, counted by (chibi test), where chibi-scheme's count (vendored.tsv) says 3",
    9007: 'aborts.scm: aborted (error: ',
    9008: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    a failing test-assert",
    9009: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    fails-78.scm",
    9010: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    (+ 1 2)\n    (- 5 1)",
    9011: '',
    9012: "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    part-1.scm\n    part-2.scm",
    9013: "the parts of whole.scm give 2 tests, where chibi-scheme's count (vendored.tsv) says 3",
}


def srfi_status(o):
    """Test: docs/srfi.md's block of the SRFIs' tests is what their targets check."""
    block = harness.srfi_block()
    with open(rlocation(o.file), encoding='utf-8') as f:
        _, current = harness.replace_srfi_block(f.read(), block)
    check(current == block, "docs/srfi.md's block of the SRFIs' tests is stale. Run `bazel run //:r7rs -- status` and "
          'commit the result.\nExpected:\n' + block)
    log("docs/srfi.md's block of the SRFIs' tests is up to date")


def report(results, mode):
    """The problems of each SRFI that fails, else None."""
    wrong = []
    for number, r in results.items():
        log(f'SRFI {number} ({mode}): {r["pass"]}/{r["total"]}, {r["expected"]} expected')
        if r['problems']:
            wrong.append(f'SRFI {number}: ' + '\n'.join(r['problems']) + '\n' + harness.tail(r['output'], 30))
    return '\n\n'.join(wrong) or None


def srfi_native(o):
    """Test: every SRFI's tests pass through the native launcher, interpreted and compiled at once.
    Each of Bazel's shards runs its share of the SRFIs, whole ones."""
    if 'TEST_SHARD_STATUS_FILE' in os.environ:
        open(os.environ['TEST_SHARD_STATUS_FILE'], 'w').close()  # this test knows about sharding
    index, total = int(os.environ.get('TEST_SHARD_INDEX', '0')), int(os.environ.get('TEST_TOTAL_SHARDS', '1'))
    suites = [harness.SrfiSuite(n) for n in harness.srfi_numbers()[index::total]]
    problems = []
    for compile in (False, True):
        mode = 'compiled at once' if compile else 'interpreted'
        wrong = report(harness.run_srfis(None, suites, compile=compile, native=rlocation(o.native)), mode)
        if wrong:
            problems.append(mode + ':\n' + wrong)
    check(not problems, 'Through the native launcher:\n' + '\n\n'.join(problems))
    log("the native launcher passes every SRFI's tests")


def srfi_runner(o):
    """Test: harness.py's runner judges the fixtures as SrfiRunner.java expects Srfi to."""
    root = join(harness.repo_root(), 'tests', 'srfi-ours', 'fixtures')
    suites = [harness.SrfiSuite(n, root) for n in _FIXTURES]
    results = harness.run_srfis(Runtime.from_manifest(o.runtime), suites)
    wrong = []
    for number, expected in _FIXTURES.items():
        r = results[number]
        problems = '\n'.join(r['problems'])
        right = (not r['problems'] and r['pass'] == r['expected']) if not expected else expected in problems
        log(f'fixture {number}: {"as expected" if right else "WRONG"} ({r["pass"]}/{r["total"]}, {r["expected"]} expected)'
            + ('\n  ' + problems.replace('\n', '\n  ') if problems else ''))
        if not right:
            wrong.append(f'{number}: expected {"a problem with " + expected if expected else "no problem"}, got:\n{problems}\n'
                         + harness.tail(r['output'], 20))
    check(not wrong, "harness.py's SRFI runner judges these fixtures wrongly:\n" + '\n'.join(wrong))


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest='command', required=True)
    sub.add_parser('status').add_argument('file')
    sub.add_parser('native').add_argument('native')
    sub.add_parser('runner').add_argument('--runtime', required=True)
    o = parser.parse_args()
    {'status': srfi_status, 'native': srfi_native, 'runner': srfi_runner}[o.command](o)
    sys.exit(0)


if __name__ == '__main__':
    main()
