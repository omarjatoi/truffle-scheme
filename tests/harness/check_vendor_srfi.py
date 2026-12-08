"""Test: `bazel run //:r7rs -- vendor-srfi` (vendor.py, plan.md M15-02), offline, on a fixture: SRFI
repositories and a chibi-scheme source tree written here, vendored into a temporary directory, the
tests run under the real chibi-scheme. A repository's tests are copied with a provenance header and
the SRFI's licence, at the commit and with the files vendored.tsv pins; chibi's test.sld where the
repository has none; chibi's counts recorded; and running the command again at the same commits
changes nothing. Nothing is fetched: the fixture's checkouts are named with --source."""

import contextlib
import hashlib
import io
import os
import shutil
import sys
import tempfile
import unittest
from os.path import exists, join
from unittest import mock

import harness
import vendor

if len(sys.argv) < 2 or not sys.argv[1].startswith('--chibi='):
    sys.exit('usage: check_vendor_srfi.py --chibi=<chibi-scheme> [unittest arguments]')
CHIBI = sys.argv.pop(1).removeprefix('--chibi=')

COMMIT = '0123456789abcdef0123456789abcdef01234567'

NOTICE = """<h2 id="copyright">Copyright</h2>
<p>&copy; 2022 A. Author.</p>
<p>Permission is hereby granted, free of charge, to any person obtaining a copy of this software.</p>
<hr>
<address>Editor: someone</address>"""

FIXTURE = {
    # An R6RS program (as SRFI 244's tests.sps is), and the repository's own licence.
    'sources/srfi-244/tests.sps': '#!r6rs\n;; Copyright (C) A. Author (2021).\n(import (rnrs (6)) (srfi :244))\n'
                                  '(define-values (a) 1)\n(assert (equal? a 1))\n',
    'sources/srfi-244/srfi-244.html': f'<html><body><h1>SRFI 244</h1>{NOTICE}</body></html>\n',
    'sources/srfi-244/LICENSES/MIT.txt': 'MIT License\n',
    'sources/srfi-244/README.org': '* SRFI 244\n',
    # No tests: chibi-scheme's test.sld is taken.
    'sources/srfi-16/srfi-16.html': f'<html><body>{NOTICE}</body></html>\n',
    # An R7RS program with SRFI 64's summary, and a file it includes, by its path from the top of the
    # repository, where chibi-scheme runs it (and resolves a program's include).
    'sources/srfi-2/tests/run.scm': '(import (scheme base) (srfi 2) (srfi 64))\n(include "tests/checks.scm")\n',
    'sources/srfi-2/tests/checks.scm': '(test-begin "and-let*")\n(test-equal 1 (and-let* ((x 1)) x))\n'
                                       '(test-equal #f (and-let* ((x #f)) x))\n(test-equal 3 (+ 1 1))\n'
                                       '(test-end "and-let*")\n',
    'sources/srfi-2/srfi-2.html': f'<html><body>{NOTICE}</body></html>\n',
    # A program another file includes (as SRFI 189's test-body.scm is: an import, then checks of a
    # check its includer defines), and what it loads; a program only a comment or a string names
    # stays one.
    'sources/srfi-189/test-srfi-78.scm': '(cond-expand ((library (srfi 78)) (import (srfi 78))))\n'
                                         '(include "test-body.scm")\n',
    'sources/srfi-189/test-body.scm': '(import (scheme base))\n(import (srfi 189))\n(check (just? (just 1)) => #t)\n'
                                      ';; (include "other.scm")\n#| (load "other.scm") |#\n(load "test-syntax.scm")\n',
    'sources/srfi-189/test-syntax.scm': '(import (scheme base))\n(check (nothing? (nothing)) => #t)\n',
    'sources/srfi-189/other.scm': '(import (scheme base) (srfi 189))\n(display "(include \\"tests/body.scm\\")")\n',
    'sources/srfi-189/tests/run.scm': '(import (scheme base) (srfi 189))\n(include "body.scm")\n',
    'sources/srfi-189/tests/body.scm': '#!r6rs\n(import (rnrs))\n',
    'sources/srfi-189/srfi-189.html': f'<html><body>{NOTICE}</body></html>\n',
    # chibi-scheme's sources, as far as the command reads them: the libraries' names say which SRFIs
    # chibi has (the real chibi-scheme runs the tests, with its own libraries).
    'chibi/VERSION': '0.12.0\n',
    'chibi/COPYING': 'Copyright (c) 2009-2021 Alex Shinn\nAll rights reserved.\n',
    'chibi/lib/srfi/2.sld': '',
    'chibi/lib/srfi/16.sld': '',
    'chibi/lib/srfi/16/test.sld': '(define-library (srfi 16 test)\n  (export run-tests)\n'
                                  '  (import (scheme base) (chibi test) (srfi 16))\n'
                                  '  (begin\n    (define (run-tests)\n      (define f (case-lambda ((x) 1) ((x y) 2)))\n'
                                  '      (test-begin "srfi-16")\n      (test 1 (f 0))\n      (test 2 (f 0 0))\n'
                                  '      (test 3 (f 0 0))\n      (test-end))))\n',
}


def snapshot(directory):
    """Every file under directory, by its path, as its sha256."""
    files = {}
    for dirpath, _, filenames in os.walk(directory):
        for name in filenames:
            with open(join(dirpath, name), 'rb') as f:
                files[os.path.relpath(join(dirpath, name), directory)] = hashlib.sha256(f.read()).hexdigest()
    return files


def manifest_rows(path, kind):
    with open(path, encoding='utf-8') as f:
        return [line.rstrip('\n').split('\t')[1:] for line in f if line.startswith(kind + '\t')]


def offline(*args, **kwargs):
    raise AssertionError('vendor-srfi fetched a repository')


class VendorSrfiTest(unittest.TestCase):

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix='vendor-srfi-test-')
        self.addCleanup(shutil.rmtree, self.dir, ignore_errors=True)
        for path, text in FIXTURE.items():
            os.makedirs(os.path.dirname(join(self.dir, path)), exist_ok=True)
            with open(join(self.dir, path), 'w', encoding='utf-8') as f:
                f.write(text)
        self.out = join(self.dir, 'out')
        vendor.CHIBI[:] = [CHIBI if os.path.isabs(CHIBI) else harness.rlocation(CHIBI)]
        vendor.CHIBI_SRC[:] = [join(self.dir, 'chibi')]
        patcher = mock.patch.object(vendor, '_fetch', offline)
        patcher.start()
        self.addCleanup(patcher.stop)

    def vendor(self, *args):
        """vendor-srfi with these arguments, from the fixture's checkouts: (status, output)."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            try:
                vendor.r7rs_vendor_srfi(list(args) + ['--source', join(self.dir, 'sources'), '--out', self.out])
                status = 0
            except SystemExit as e:
                status = e.code
        return status, out.getvalue()

    def test_a_repository_with_tests_needs_them_named(self):
        status, output = self.vendor('244', '--commit', COMMIT)
        self.assertEqual(status, 1, output)
        self.assertIn('name the files to vendor with --files', output)
        self.assertIn('tests.sps', output)
        self.assertFalse(exists(join(self.out, '244')))

    def test_a_repository_s_tests_with_header_and_licence(self):
        status, output = self.vendor('244', '--commit', COMMIT, '--files', 'tests.sps')
        self.assertEqual(status, 0, output)
        with open(join(self.dir, 'sources/srfi-244/tests.sps'), 'rb') as f:
            upstream = f.read()
        with open(join(self.out, '244', 'tests.sps'), 'rb') as f:
            vendored = f.read()
        header, body = vendored[:-len(upstream)].decode('utf-8'), vendored[-len(upstream):]
        self.assertEqual(body, upstream, 'the file follows the header unchanged')
        self.assertIn('https://github.com/scheme-requests-for-implementation/srfi-244 at ' + COMMIT, header)
        self.assertIn('tests.sps (sha256 %s)' % hashlib.sha256(upstream).hexdigest(), header)
        self.assertTrue(all(line.startswith(';; ') for line in header.splitlines()), header)
        with open(join(self.out, '244', 'COPYING'), encoding='utf-8') as f:
            licence = f.read()
        self.assertIn('© 2022 A. Author.', licence)
        self.assertIn('Permission is hereby granted, free of charge,', licence)
        self.assertNotIn('Editor', licence, 'the section ends at the rule')
        self.assertTrue(exists(join(self.out, '244', 'LICENSES', 'MIT.txt')))
        self.assertFalse(exists(join(self.out, '244', 'README.org')), 'only the files named, and licences')
        manifest = join(self.out, '244', 'vendored.tsv')
        self.assertEqual(manifest_rows(manifest, 'source'),
                         [['repository', 'https://github.com/scheme-requests-for-implementation/srfi-244', COMMIT]])
        self.assertEqual(manifest_rows(manifest, 'file'),
                         [['tests.sps', 'tests.sps', hashlib.sha256(upstream).hexdigest(), 'r6rs-program']])
        self.assertEqual(manifest_rows(manifest, 'chibi'), [['-', '-', '-', 'chibi-scheme has no (srfi 244)']])

    def test_chibi_s_test_where_the_repository_has_none(self):
        status, output = self.vendor('16', '--commit', COMMIT)
        self.assertEqual(status, 0, output)
        with open(join(self.out, '16', 'test.sld'), encoding='utf-8') as f:
            self.assertIn('chibi-scheme 0.12.0', f.readline())
        with open(join(self.out, '16', 'COPYING'), encoding='utf-8') as f:
            self.assertEqual(f.read(), FIXTURE['chibi/COPYING'])
        manifest = join(self.out, '16', 'vendored.tsv')
        self.assertEqual(manifest_rows(manifest, 'source'), [['chibi', 'https://github.com/ashinn/chibi-scheme', '0.12.0']])
        self.assertEqual(manifest_rows(manifest, 'file')[0][::3], ['test.sld', 'chibi-test'])
        # chibi passes two of the three tests, counted from (chibi test)'s summary.
        self.assertEqual(manifest_rows(manifest, 'chibi'), [['test.sld', '2', '3', '(chibi test)']])

    def test_an_r7rs_program_runs_under_chibi_where_it_has_the_srfi(self):
        status, output = self.vendor('2', '--commit', COMMIT, '--files', 'tests/run.scm', 'tests/checks.scm')
        self.assertEqual(status, 0, output)
        manifest = join(self.out, '2', 'vendored.tsv')
        self.assertEqual([row[3] for row in manifest_rows(manifest, 'file')], ['r7rs-program', 'included'])
        self.assertEqual(manifest_rows(manifest, 'chibi'), [['tests/run.scm', '2', '3', '(srfi 64)']])

    def test_a_program_another_file_includes_or_loads_is_included(self):
        files = ['test-srfi-78.scm', 'test-body.scm', 'test-syntax.scm', 'other.scm', 'tests/run.scm', 'tests/body.scm']
        status, output = self.vendor('189', '--commit', COMMIT, '--files', *files)
        self.assertEqual(status, 0, output)
        kinds = {row[0]: row[3] for row in manifest_rows(join(self.out, '189', 'vendored.tsv'), 'file')}
        # test-body.scm by its includer, test-syntax.scm by a load, tests/body.scm by a path from its
        # includer's directory; not other.scm, which only a comment and a string name.
        self.assertEqual(kinds, {'test-srfi-78.scm': 'included', 'test-body.scm': 'included', 'test-syntax.scm': 'included',
                                 'other.scm': 'r7rs-program', 'tests/run.scm': 'r7rs-program', 'tests/body.scm': 'included'})

    def test_again_at_the_same_commits_changes_nothing(self):
        self.assertEqual(self.vendor('244', '--commit', COMMIT, '--files', 'tests.sps')[0], 0)
        self.assertEqual(self.vendor('16', '--commit', COMMIT)[0], 0)
        self.assertEqual(self.vendor('2', '--commit', COMMIT, '--files', 'tests/run.scm', 'tests/checks.scm')[0], 0)
        before = snapshot(self.out)
        # A file that isn't the command's goes: the directory is the command's alone.
        with open(join(self.out, '244', 'stray.scm'), 'w', encoding='utf-8') as f:
            f.write('(display 1)\n')
        # The pinned commits and files, from each vendored.tsv; chibi's test.sld fetches nothing.
        status, output = self.vendor('244', '16', '2')
        self.assertEqual(status, 0, output)
        self.assertEqual(snapshot(self.out), before)

    def test_a_checkout_that_is_no_repository_needs_its_commit(self):
        self.assertEqual(self.vendor('244', '--commit', COMMIT, '--files', 'tests.sps')[0], 0)
        before = snapshot(self.out)
        status, output = self.vendor('244', '--commit', 'HEAD')
        self.assertEqual(status, 1, output)
        self.assertIn('is no git checkout: name its commit with --commit', output)
        self.assertEqual(snapshot(self.out), before)


class PartsTest(unittest.TestCase):

    def test_kinds(self):
        def kind(path, text, number=16):
            return vendor.srfi_file_kind(number, path, text.encode('utf-8'))
        self.assertEqual(kind('t.sps', '#!r6rs\n(import (srfi :16))'), 'r6rs-program')
        self.assertEqual(kind('t.scm', ';; c\n#| block |#\n(import (rnrs) (srfi :16))'), 'r6rs-program')
        self.assertEqual(kind('t.scm', '(import (scheme base) (srfi 16))'), 'r7rs-program')
        self.assertEqual(kind('t.sld', '(define-library (srfi 16 test) (export run-tests))'), 'chibi-test')
        self.assertEqual(kind('t.sld', '(define-library (srfi 16 test) (export run-tests))', 17), 'r7rs-library')
        self.assertEqual(kind('t.sls', '(library (srfi :16) (export) (import (rnrs)))'), 'r6rs-library')
        self.assertEqual(kind('t.scm', '(test-begin "x")'), 'included')
        self.assertEqual(kind('t.pgm', 'P2'), 'data')

    def test_includes(self):
        def includes(path, text):
            return vendor.srfi_includes(path, text.encode('utf-8'))
        self.assertEqual(includes('t/a.scm', '(include "b.scm" "../c.scm")\n[load "d.scm"]\n(include-ci "e.scm")'),
                         {'t/b.scm', 'b.scm', 'c.scm', '../c.scm', 't/d.scm', 'd.scm', 't/e.scm', 'e.scm'})
        self.assertEqual(includes('a.scm', ';(include "b.scm")\n#;(load "c.scm")\n#| (load "d.scm") |#\n'
                                  '(display "(include \\"e.scm\\")")\n(display #\\")(load "f.scm")'), {'f.scm'})
        self.assertEqual(includes('a.txt', '(include "b.scm")'), set())

    def test_counts(self):
        chibi = 'srfi-1: ....\n    3 out of 3 (100.0%) tests passed in 0.1 seconds.\n9 out of 10 (90.0%) tests passed in 0.2 seconds.\n'
        self.assertEqual(vendor.srfi_counts(chibi, 1), (9, 10, '(chibi test)'))
        self.assertEqual(vendor.srfi_counts('\x1b[32m1 out of 1 (100.0%) test passed in 0 seconds.\x1b[0m', 0),
                         (1, 1, '(chibi test)'))
        # Two outermost groups, each with its summary (SRFI 158's test.sld): summed, nested ones not.
        groups = ('srfi-158: generators: \n    17 out of 17 (100.0%) tests passed in 0.1 seconds.\n'
                  '64 out of 64 (100.0%) tests passed in 0.1 seconds.\n3 out of 3 (100.0%) subgroups passed.\n'
                  'srfi-158: accumulators: \n12 out of 12 (100.0%) tests passed in 0.1 seconds.\n')
        self.assertEqual(vendor.srfi_counts(groups, 0), (76, 76, '(chibi test)'))
        srfi64 = '# of expected passes      5\n# of unexpected failures  2\n# of expected failures    1\n'
        self.assertEqual(vendor.srfi_counts(srfi64, 0), (6, 8, '(srfi 64)'))
        # Two outermost groups, each with its runner's summary: summed.
        self.assertEqual(vendor.srfi_counts(srfi64 + '# of expected passes      3\n', 0), (9, 11, '(srfi 64)'))
        self.assertEqual(vendor.srfi_counts('; *** checks *** : 4 correct, 1 failed.', 0), (4, 5, '(srfi 78)'))
        # Larceny's test library's summary, as SRFI 128's .sps copies it.
        self.assertEqual(vendor.srfi_counts('158 tests passed\n', 0), (158, 158, '(tests scheme test)'))
        self.assertEqual(vendor.srfi_counts('2 tests failed:\n\nExpression:\n (f)\n\n2 of 158 tests failed.\n', 0),
                         (156, 158, '(tests scheme test)'))
        self.assertEqual(vendor.srfi_counts('', 0), (1, 1, 'exit 0'))
        self.assertEqual(vendor.srfi_counts('', 70), (0, 1, 'exit 70'))

    def test_copyright_sections(self):
        nested = ('<h1>Copyright</h1><h2>Text</h2><p>Copyright (C) A (1999).</p><h2>Code</h2><p>Use as you please.</p>'
                  '<h1>Index</h1><p>not this</p>')
        self.assertEqual(vendor.srfi_copyright(nested), 'Text\n\nCopyright (C) A (1999).\n\nCode\n\nUse as you please.')
        anchored = '<h2 id="c"><a href="#c">&para;</a> Copyright</h2>\n<p>&copy; B.</p></body>'
        self.assertEqual(vendor.srfi_copyright(anchored), '© B.')
        self.assertIsNone(vendor.srfi_copyright('<h1>Abstract</h1><p>no notice</p>'))


if __name__ == '__main__':
    unittest.main()
