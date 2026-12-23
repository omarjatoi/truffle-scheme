# The SRFIs' tests: ours, and how they all run

`tests/srfi/<N>/` holds a SRFI's own tests, vendored and read-only
(`tests/srfi/README.md`). This directory holds ours, which aren't read-only
(design.md D21, "How the tests run"; plan.md M15-03):

- `<N>/`: a SRFI's tests of ours and a `tests.tsv` that names them. For a
  SRFI with nothing to vendor, they are all its tests. For a vendored SRFI,
  the `tests.tsv` also says what its `vendored.tsv` can't (a vendored
  file's number of tests), and the programs, if any, run beside the
  vendored files: tests of ours for what they and `tests/diff` don't cover
  (`1/`, `117/`, `128/`, `158/`), or a program that runs vendored files no
  driver runs as they are, by including them (`117/`'s `list-queues.scm`,
  `228/`'s `srfi-228.scm`).
- `drivers/`: the programs that run a file of a kind that isn't an R7RS
  program.
- `fixtures/`: the runner's own tests (`//tests:srfi_runner`,
  `//tests:srfi_runner_harness`), SRFIs numbered from 9001 that no target
  runs.

## The targets

Each SRFI with a `tests/srfi/<N>/vendored.tsv` or a
`tests/srfi-ours/<N>/tests.tsv` is a SRFI with tests, found by a glob
(`tests/harness/defs.bzl`, `srfi_tests`), so adding one edits no BUILD
file:

```
bazel test //tests:srfi_16                # interpreted
bazel test //tests:srfi_compile_16        # compiled at once (also srfi_torture_16, srfi_torture_owned_16)
bazel test //tests:srfi                   # every SRFI in the four modes, the runner's tests, docs/srfi.md's block
bazel test //tests:srfi_native            # every SRFI through the native launcher (manual)
bazel run //:r7rs -- test --srfi 16 -v    # one (or --srfi all), ad hoc: --compile, --torture, --torture-owned, --native FILE
bazel run //:r7rs -- status               # rewrite docs/srfi.md's block (and plan.md's)
bazel run //:r7rs -- conformance-report   # the last results, with a table of SRFIs
```

A target runs each file of the SRFI in a fresh context of one JVM, in a
working directory that links the files of both directories (chibi runs a
program from the top of its directory), with `tests/lib`, the directories
themselves and a directory where a chibi-test is `(srfi N test)` on the
library path. It passes when every file ran to its end and gave its number of
tests, and every test passed but the SRFI's rows of `tests/srfi/README.md`'s
Exceptions table, which must fail. `tests/driver/scheme/driver/Srfi.java` is
the runner of the Bazel targets; `tests/harness/harness.py`'s `SrfiSuite`
the same in Python, for the native launcher and `r7rs -- test --srfi`. A
target's log gives each file's time (`SRFI 132 (compile): departures.scm
took 40.3 s`, the first file's with the JVM's start): ConformanceRunner gives
a file 120 s, and a file compiled at once that takes more than about a minute
on the executors runs in parts (below).

A target has 900 s for all its files, and the slowest target decides how long
CI takes. One that takes more than about four minutes runs in Bazel shards,
each with its share of the files on an executor of its own: `_SRFI_SHARDS` in
`tests/harness/defs.bzl` gives the number, by mode and SRFI (SRFI 115
compiled at once: 6). A file runs in one shard, and more
shards than files fail. A SRFI with Exceptions rows can't have shards, and
its target fails if it does: a row doesn't name its test's file, so a shard
couldn't tell whose it is. Each shard's log is in
`bazel-testlogs/tests/<target>/shard_<n>_of_<m>/`; `conformance-report` adds
the shards up.

## Kinds, and how each runs

| Kind | Runs as |
|---|---|
| `r7rs-program` | itself |
| `chibi-test` | `drivers/chibi-test.scm N`: imports `(srfi N test)`, the file, and calls `run-tests`; `tests/lib` has the `(chibi test)` and `(chibi)` shims |
| `r6rs-program` | `drivers/r6rs-program.scm FILE`: reads it as data, `#!r6rs` a comment and brackets parentheses, `(rnrs ...)` as `tests/lib`'s `(tests rnrs)`, version references dropped, a SRFI library's R6RS name as the R7RS one the SRFI gives it (SRFI 227's `(srfi :227 opt-lambda definitions)`), and evaluates its body as one body |
| `r7rs-library`, `r6rs-library`, `included`, `data` | not run: a test imports, includes or reads them |

A kind no driver runs (a file written for an implementation's top level,
another test API) gets a driver here, and a row in `Srfi.java`'s and
`harness.py`'s `DRIVERS`, by the task that needs it. A shim lacking a binding
a test uses (`(chibi)`, `(tests rnrs)`) gets it in portable R7RS.

## Counting

A file's tests are counted from its output: the `(chibi test)` shim's
`@@r7rs-test` lines; SRFI 64's simple runner's summaries (`# of expected
passes  N`, ...), summed, as the runner each outermost group installs reports
its own, and its `FAIL name` and `XPASS name` lines; SRFI 78's last
`check-report` line (`*** checks *** : C correct, F failed`); the summary of
Larceny's test library (`tests/scheme/test.sld`, which a SRFI's test may
copy, as SRFI 128's does: `N tests passed`, or `F of N tests failed.` after
an `Expression:` and the expression, written on the next line, for each
failing test); else its end: one test, named after the file, which passes
when the program ends normally or exits with 0. A failing test is named as
the runner reports it: the shim's label, SRFI 64's test name, the expression
Larceny's report writes, else the file. That name is what an Exceptions
row's Test column gives.

A file must give its number of tests (failing ones included), from the
first of:

1. its `tests.tsv` row;
2. the number chibi-scheme ran, `vendored.tsv`'s `chibi` row (the
   differential comparison with chibi: the same tests run here);
3. one, for a test counted by its end.

## `tests.tsv`

Tab-separated, `#` comments; paths relative to the directory they are in:

| Row | Fields | |
|---|---|---|
| `file` | path, kind, tests | a test of ours, in `tests/srfi-ours/<N>/` |
| `tests` | path, tests | a vendored file's number of tests, where chibi gives none (or not the same) |
| `parts` | path, then the parts' paths | a vendored file that runs only in parts, the programs of ours its `file` rows name (below) |

## Adding a SRFI's tests

- **Vendored, and chibi counted each file it runs** (or it is counted by its
  end): `bazel run //:r7rs -- vendor-srfi <N> ...` (`tests/srfi/README.md`),
  then `bazel run //:r7rs -- status`. No other change.
- **Vendored, with a file chibi didn't count** (chibi lacks the SRFI, or the
  file is SRFI 64's, 78's or an R6RS program's without chibi's numbers): one
  more file, `tests/srfi-ours/<N>/tests.tsv`, a `tests` row per such file.
- **Vendored, with a file no driver runs as it is** (written for an
  implementation's top level, say): a program of ours in
  `tests/srfi-ours/<N>/` that includes or loads it, with a `file` row; the
  vendored file stays as it is, and its `vendored.tsv` kind (`included`) runs
  nothing. `vendor-srfi` takes a program another of the files it vendors
  includes or loads (`include`, `include-ci` or `load` of a string, outside
  comments) for `included` too, whatever its first form: it runs where its
  includer runs it, with what its includer defines (SRFI 189's
  `test-body.scm`, which `189/test-srfi-78-runner.scm` runs).
- **Vendored, with a file too long to run whole** (over ConformanceRunner's
  120 s compiled at once, whatever its kind): part programs of ours, each
  with a `file` row and its number of tests, and a `parts` row that names
  the vendored file and the parts, so no runner runs it whole. The parts'
  tests must add up to the file's, where its `tests` row or chibi counts
  them, or the target fails. A part reads the file as data and runs its
  share in the interaction environment, through tests/lib's `(tests
  parts)`, which refuses to run unless the parts table names each unit (a
  test group, say) once:

  ```scheme
  ;; test-1.scm, part 1 of 3: the file's test groups in three runs of consecutive ones
  (import (scheme base) (scheme eval) (scheme repl) (tests parts))
  (eval '(import (chibi test)) (interaction-environment))  ; what the file uses but doesn't import
  (run-part "test-1.scm" 3 1 (read-forms "test.scm") test-group-name)
  ```

  `parts` may be a list of parts instead, each a list of unit names;
  `part-forms` gives a part's forms without running them, for a test whose
  units are inside another form (a library's `run-tests`).
- **Ours**: `tests/srfi-ours/<N>/` with the test files and a `tests.tsv`
  with a `file` row each; an R7RS program using `(srfi 64)`, `(srfi 78)` or
  the `(chibi test)` shim. A vendored SRFI may have them too, beside its
  vendored files.
- **A test that expects a result where the SRFI says "it is an error"**, or
  one the SRFI's text contradicts (the maintainer decides on each): a row of
  `tests/srfi/README.md`'s Exceptions table, with the SRFI's text.

Then `bazel test //tests:srfi_<N> //tests:srfi_compile_<N>
//tests:srfi_torture_<N> //tests:srfi_torture_owned_<N> //tests:srfi_status`.
