# Vendored SRFI tests

Read-only (AGENTS.md "Never"), but for the Exceptions table below: each
SRFI's own tests, in a directory of its own, `tests/srfi/<N>/`, which
`bazel run //:r7rs -- vendor-srfi <N>` alone writes (design.md D21,
"Testing"; plan.md M15-02). Of M15's 194 libraries, 116 have tests in their
SRFI's repository and 11 more only chibi-scheme's (plan.md M15-02); the other
67 get tests of ours, which live beside these and aren't read-only (M15-03).

## Where they come from

- **The SRFI's repository**,
  `https://github.com/scheme-requests-for-implementation/srfi-<N>`, at a
  pinned commit: the files that are its tests, and what they include or
  load, at their paths in the repository (so a relative `include` still
  finds its file).
- **chibi-scheme 0.12's `lib/srfi/<N>/test.sld`** (`@chibi_src`, the source
  the differential tests' chibi-scheme is built from), where the repository
  has no tests: the library `(srfi <N> test)`, which exports `run-tests`, as
  `test.sld`.

## What is in a directory

- The test files, each Scheme file with a three-line provenance header (its
  source, commit or version, its path upstream and that file's sha256) and
  then upstream's bytes unchanged, its own copyright notice included. Other
  files (data a test reads) are copied as they are.
- `COPYING`, the licence: for a repository, the Copyright section of the
  SRFI's document (`srfi-<N>.html` at the same commit), the SRFI process's
  MIT-style licence that covers the repository; for chibi-scheme's test,
  chibi-scheme's own `COPYING` (BSD-3-Clause). A repository's own licence
  files (`LICENSE`, `LICENSES/`) are copied too.
- `vendored.tsv`, which pins it all: a `source` row (repository or chibi,
  its URL, the commit or chibi's version), a `file` row per test file (its
  path here and upstream, upstream's sha256, its kind, below), a `licence`
  row per licence file, and `chibi` rows: chibi-scheme's counts.

A file's kind, from its first form:

| Kind | What it is | How it runs |
|---|---|---|
| `r7rs-program` | an R7RS program (`(import ...)`) | as it is |
| `chibi-test` | chibi's `(srfi <N> test)` library | a program that imports it and calls `(run-tests)` |
| `r7rs-library` | another `define-library`, which a test imports | imported |
| `r6rs-program`, `r6rs-library` | R6RS (`#!r6rs`, `(rnrs ...)`, `library`) | through a driver of ours |
| `included` | Scheme with no `import`: code a test includes or loads, or a test written for an implementation's top level | included by a test, or through a driver of ours |
| `data` | not Scheme source | read by a test |

A vendored file is never edited. A test that isn't an R7RS program (an R6RS
program or library, a file written for a top level, another implementation's
test API) runs through a driver of ours that imports what it needs and
`include`s the file; the drivers are ours, not vendored, and M15-03's runner
runs them. SRFI 244's `tests.sps`, an R6RS program that uses `assert`, is
the first.

## chibi-scheme's counts

Vendoring runs each test chibi-scheme can run, where chibi 0.12 has the SRFI
(`lib/srfi/<N>.sld`), in a copy of the directory, to check the copy and
record a reference: an `r7rs-program` from the directory's top, where
upstream runs it (chibi resolves a program's `include` from there), and a
`chibi-test` from the copy, imported ahead of chibi's own. The `chibi` row
gives the file, the tests chibi passes and the tests it runs, counted from
`(chibi test)`'s summary, SRFI 64's or SRFI 78's, else from the exit status
(one test, which passes with status 0). Where chibi doesn't have the SRFI,
or nothing here is a program it can run, the row says so instead. A test
chibi fails is recorded, not fixed: chibi is a reference, not the
specification (design.md D19).

## Vendoring

The first time, name the files (the command lists the repository's
candidates, its Scheme files whose path says `test` or `check`); where the
repository has none, it takes chibi-scheme's `test.sld`:

```
bazel run //:r7rs -- vendor-srfi 244 --files tests.sps
bazel run //:r7rs -- vendor-srfi 16
```

Again, at the commit and with the files `vendored.tsv` pins, which changes
nothing (`//tests:vendor_srfi` checks that, offline, on a fixture):

```
bazel run //:r7rs -- vendor-srfi 244 16
```

`--commit <hash>` (or `HEAD`, the default branch's) moves the pin, `--files`
changes the list, `--chibi` takes chibi-scheme's test even where the
repository has tests, and `--source DIR` reads checkouts `DIR/srfi-<N>`
instead of fetching them (with `--commit` unless they are git checkouts). The
command replaces the whole directory, and needs `git` and the network unless
`--source` is given or the test is chibi-scheme's.

## Exceptions

A vendored test that expects a particular result where the SRFI says "it is
an error" fails by design, as we signal the error (design.md D8, D21), and
M15-03's runner requires it to fail. Each row is the SRFI, the test as the
runner reports it, what the test expects, and the SRFI's text that makes it an
error. Add a row only with that text.

A vendored test whose expected result the SRFI's own text contradicts is
upstream's mistake, and is listed too, with the text that gives the other
result; the maintainer decides on each (design.md D21). A test that fails for
any other reason is a bug.

| SRFI | Test | Upstream's result | The SRFI |
|---|---|---|---|
| 152 | `base cases for extended string comparisons` | `(#t ...)`: each of the ten comparisons, called with no string and with one, gives `#t`, as its sample's extension of R7RS's do | "string=? string1 string2 string3 ... → boolean (R5RS)", and the other nine alike, two strings or more; "It is an error to pass values that violate the specification above." (Its R7RS procedures are R7RS's, re-exported: "this SRFI is inherently compatible with R7RS-small", design.md D21) |
| 4 | `test f32: error` | f32vectors made from exact integers, `(make-f32vector 3 3)`, `(f32vector 1 2 3)` and `(list->f32vector '(3 2 1))`, of 3.0, 1.0, 2.0, ... (tests/srfi-ours/4/shared.scm runs the test a check at a time) | "It is an error if TAGvalue is not the same type as the elements of the TAGvector datatype (for example if an exact integer is passed to f64vector)." The elements of f32vectors are "inexact real" |
| 4 | `test f64: error` | f64vectors made from exact integers, as for f32 | The same: "for example if an exact integer is passed to f64vector" |
| 143 | `test-163` | `#t`: `(fxbit-set? 10000 -1)`, bit 10000 of -1, its sign | "(fxbit-set? index i) Semantically equivalent to SRFI 151 bit-set?, except that it is an error for index to be larger than or equal to fx-width." (fx-width is 64) |
| 143 | `test-167` | `#t`: `(fxbit-set? 1000 -1)`, as `test-163` | The same |
| 153 | `(oset-map symbol->string string-ci-comparator (oset eq-comparator (quote a) (quote b) (quote c) (quote d) (quote e)))` | `oset7`: an oset of the symbols over `eq-comparator`, mapped to strings | SRFI 153: "It is an error if comparators used with the procedures of this SRFI do not provide an ordering predicate." The test's `eq-comparator` is SRFI 128's `(make-eq-comparator)`, whose ordering "is implementation-defined ... It may signal an error instead" (SRFI 128); ours, the sample's, has none |
| 153 | `(oset-map/monotone symbol->string string-ci-comparator (oset eq-comparator (quote a) (quote b) (quote c) (quote d) (quote e)))` | the same, by `oset-map/monotone` | the same |
| 153 | `(oset-filter number? oset8)` | an oset over `default-comparator` that `oset=?` calls equal to `oset6`, over `number-comparator` | SRFI 153: "It is an error for any procedure defined in this SRFI to be invoked on osets with distinct comparators (in the sense of eq?)." `oset8`'s comparator is `default-comparator`, `oset6`'s and `oset7`'s are the test's `number-comparator` and `string-comparator`; and of `oset=?`: "it is explicitly not an error if oset=? is invoked on mappings that do not share the same comparator. In that case, #f is returned." |
| 153 | `(oset-remove number? oset8)` | the same, equal to `oset7`, over `string-comparator` | the same |
| 153 | `(and (oset=? (car vlist) oset6) (oset=? (cadr vlist) oset7))` | `#t`: `oset-partition`'s two osets, over `default-comparator`, equal to `oset6` and `oset7` | the same |
| 153 | `(oset number-comparator 100 200 300 400 500)` | `oset4`, `(oset-unfold/ordered (lambda (x) (= x 5)) (lambda (x) (* x 100)) (lambda (x) (+ x 1)) 1 number-comparator)`, is {100, ..., 500} (the same test of `oset3`, which has the same label, passes) | The text contradicts it (design.md D21). SRFI 153: `oset-unfold`: "If the result of applying the predicate stop? to seed is true, return the oset. Otherwise, apply the procedure mapper to seed. The value that mapper returns is added to the oset. Then get a new seed by applying the procedure successor to seed, and repeat this algorithm"; `oset-unfold/ordered`: "The same as oset-unfold, except that it is an error if the elements are not generated in order". The seed 5 stops, so 500 is not added: `oset4` is {100, 200, 300, 400} |
| 153 | `(let-values (((set last) (oset-accumulate (lambda (terminate i) (if (< i 1) (terminate i) (values (* i 100) (- i 1)))) number-comparator 5))) (and (oset=? set oset4) (zero? last)))` | `#t`: an accumulated oset, {100, ..., 500}, equal to `oset4` | the same |
