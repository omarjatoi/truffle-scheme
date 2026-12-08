# Differential fuzzer

Random R7RS-small programs, run under chibi-scheme and under ours; a program
whose stdout or exit status differs is minimised and saved (design.md D19).

```
bazel run //:r7rs -- fuzz --seed 7 --count 2000                    # interpreted
bazel run //:r7rs -- fuzz --seed 7 --count 500 --mode compile,torture,torture-owned
bazel build //:scheme-native && bazel run //:r7rs -- fuzz --seed 7 --count 500 --mode native
bazel run //:r7rs -- fuzz --seed 7 --start 130 --count 10 --print  # the programs, not run
bazel test //tests/fuzz:fuzz_smoke                                 # a fixed seed's 300 programs
bazel test //tests/fuzz:fuzz_smoke_native                          # the same, native (Linux, executors)
bazel test --platforms=//bazel/platforms:macos_arm64 //tests/fuzz:fuzz_smoke_native   # native, here
bazel test //tests/fuzz:fuzz_campaign                              # the campaigns (below), every mode
bazel test //tests/fuzz:fuzz_campaign_torture_1003                 # one mode's, one seed's
```

- **Programs** (`gen.py`) are typed expression trees over the base library and
  `(scheme case-lambda char cxr eval inexact lazy read write)`: the numeric
  tower at the fixnum and bignum boundaries, characters, strings, symbols,
  lists, vectors, bytevectors, records, closures and `apply`, `map` and
  `for-each`, named `let` and `do`, `call/cc` (escapes and re-entry),
  `dynamic-wind`, `guard`, `raise` and handlers, `values`, `case`, `cond`,
  `quasiquote`, `syntax-rules` (with templates that test hygiene), string
  ports, `parameterize`, promises, `eval`, tail loops and deep recursion.
  Each program `write`s the values of a few expressions, a line each, and
  may end with `exit` or an uncaught `raise`. Program *n* of a seed is always
  the same (`--start n --count 1`).
- **Only defined behaviour**: the generator guards indices, divisors and
  ranges, lets at most one argument of a call leave non-locally (R7RS leaves
  the order of evaluation open), and never writes what R7RS leaves open
  (procedures, records, `eof`) nor relies on what chibi-scheme is known to
  get wrong (below). A difference is a bug in one of the two.
- **Files**: `--batch` programs (default 10) share a file, one process. The
  saved files, `<mode>-<seed>-<start>.scm` and the minimised
  `<mode>-<seed>-<start>.min.scm`, go in `--out` (default
  `$TMPDIR/r7rs-fuzz`); `bazel run //:r7rs -- diff FILE` reruns one.
- **Minimising**: delta debugging over the top-level forms, then over the
  tree (a node replaced by one of its children or a small constant, or a
  list element dropped), at most `--budget` runs; a smaller program counts
  only if it differs the same way (exit statuses, whether stdout differs,
  the Java exception ours crashed with) and writes nothing the original
  didn't (`#<...>`, NaNs, complex numbers), which R7RS leaves open.
- **Modes**: `interp`, `compile` (compile at once), `torture` and
  `torture-owned`, as the conformance tests run them: all but `interp` with
  Java's and Truffle's detailed assertions (`-ea
  -Dtruffle.DetailedAssertions=true`, `harness.ASSERTION_VM_ARGS`), as the
  Bazel compile and torture tests have them, so a failed one is a crash of
  ours. They are JVM options, which the native launcher has none for: a run
  through it (`harness.vm_args(native=True)`) takes only the mode's launcher
  options. chibi-scheme runs once per file, whatever the modes. `--jobs`
  (default 4) runs files in parallel.
- **`native`**: through the native launcher, as `//tests:conformance_native`
  runs it: interpreted (`--engine.Compilation=false`), with
  `--vm.XX:+AbortVMOnCompilationFailure` (`harness.native_test_options()`),
  and nothing else. The launcher is the checkout's `bazel-bin/scheme-native`,
  or the one `--native FILE` names; build it first (`bazel build
  //:scheme-native`, a minute and about 3 GB), since the command doesn't, and
  without one it stops and says so. `--native` without `--mode native` is an
  error, not ignored. There are no native torture modes: a native image fixes
  `scheme.Torture` when it is built (design.md D17). Its mismatches are
  minimised and saved as the other modes' are, as `native-<seed>-<start>.scm`;
  the native launcher has no `diff` command, so rerun one with
  `bazel-bin/scheme-native FILE` and compare it with chibi-scheme's output.
  `//tests/fuzz:fuzz_smoke_native` runs `fuzz_smoke`'s programs this way,
  only when named, like the other native tests.

## Triage

Decide each difference by R7RS's text and its errata (https://r7rs.org),
not by what chibi-scheme does. Ours: fix it (a test first; the minimised
program goes in `tests/diff/` when chibi-scheme is right). chibi-scheme's,
or unspecified: make the generator stay clear of it, and list it below.

## chibi-scheme's departures from R7RS

The driver undoes the first three in chibi-scheme's stdout before comparing;
the generator stays clear of the others (`gen.py` says where). It makes no
complex numbers at all, so the rows with a complex operand can't arise (#249
found the two of `-`, which `tests/diff/numbers-complex-edges.scm` works
around; M13-02 those of `atan` and of writing a NaN imaginary part, which
`tests/diff/numbers-division-branch-cuts.scm` and
`tests/diff/numbers-complex-special-values.scm` stay clear of).

| What | chibi-scheme | R7RS |
|---|---|---|
| A flonum of one digit and an exponent | `1e+21` | §6.2.7: the result "contains a decimal point" (D9); ours writes `1.0e+21` |
| A negative ratio whose denominator is 2^62 | `-1/-4611686018427387904`, and computes with it as if it were positive: `(+ (/ -5 (expt 2 62)) 1)` is `(2^62+5)/2^62` | §6.2.7, §2.1: `-1/4611686018427387904`; §6.2.6: `(2^62-5)/2^62` |
| Bytevectors | `#u8(#x28 #xA4)` | §6.9 leaves the notation of the bytes open; ours writes `#u8(40 164)` (not a bug) |
| `/` of negative bignums, with a ratio for quotient | negates them **in place**: `(define g -9223372036854775809) (/ 5 g)` leaves `g` positive, and a literal dividend changes sign each time its code runs | §6.2.6: numbers are values; §3.4: literals are constants |
| `-` of a ratio and a complex number | crashes (SIGSEGV, exit status 139): `(- 1/2 1+2i)`, `(- 1/2 3.+4.i)`; its `sexp_sub` turns the ratio into a flonum and passes that on as a complex number | §6.2.6: the difference, `-1/2-2i` and `-2.5-4.0i` |
| `-` with a complex operand (the second, if both are) | negates **in place** the flonums the complex number was made from: `(define x 7.5) (- 1 (make-rectangular x 1.))` leaves `x` -7.5, and the literal `1.` of `(make-rectangular 1. -0.)` changes sign each time `(- 2. ...)` of it runs (`sexp_complex_copy` gives the original its fresh parts and the copy, which `-` negates, the old ones) | §6.2.6: numbers are values; §3.4: literals are constants |
| `atan` of a complex number whose real part is an exact 0, as `+2.i` reads | crashes (SIGSEGV, exit status 139): `(atan +2.i)`, `(atan +0.5i)`, `(atan (make-rectangular 0 2.))`; `(atan 0.+2.i)` works | §6.2.6: (log(1+iz) − log(1−iz))/2i, `1.5707963267948966+0.5493061443340549i` for `+2.i` |
| `write` of a complex number with a NaN imaginary part | `1.0++nan.0i`, which reads as `#f` | §6.2.7, §7.1.1: `1.0+nan.0i` |
| `floor/`, `floor-quotient`, `floor-remainder` with an operand of magnitude 2^62 or more; `truncate/` at ±2^62 | `(floor/ 100 -1022799909500023965235)` is `0 1022799909500023965335` | §6.2.6: `-1 -1022799909500023965135` |
| `expt` of a non-integer ratio to a negative power | `(expt 2/3 -2)` is `1` | §6.2.6: `9/4` |
| `rationalize` when the interval holds 0 | `(rationalize 5 10)` is `-5` | §6.2.6: the simplest rational in the interval, 0 |
| `gcd` and `lcm` of one negative argument; `lcm` of 0 | `(gcd -20)` is `-20`; `(lcm 0 5)` divides by zero | §6.2.6: "always non-negative"; 0 |
| `abs` of `-0.0` | `-0.0` | §6.2.6: the absolute value, `0.0` |
| `log` of `-0.0` | `-inf.0` | §6.2.6: "`(log -0.0)` returns `-inf.0+πi`" |
| `max` and `min` with a NaN after the first argument | `(max 1 +nan.0)` is `1.0` | §6.2.4: "An arithmetic operation where one operand is NaN returns NaN", unless every rational in its place gives the same result |
| `expt` of a negative flonum to a non-integer power | `(expt -2. 0.5)` is `+nan.0` (C's `pow`) | §6.2.6: e^(z2 log z1), a complex number, `8.7e-17+1.414213562373095i` |
| `integer?` of an infinity | `(integer? -inf.0)` is `#t` | §6.2.6: integers are rationals, and `(rational? -inf.0)` is `#f` |
| Reading flonums with an exponent or leading zeros | `1.5e-05` reads as `1.5000000000000002e-05`, `126.5991` as `126.59909999999999` | §6.2.6: `(string->number (number->string z))` must give z back |
| `inexact` of a bignum | `(inexact 291803963674569850706)` is `2.9180396367456987e+20` | §6.2.6: the closest inexact number, `2.9180396367456983e+20` |
| `string->number` in radix 16 of a ratio with a bignum numerator | `#f` | §6.2.7: the number `number->string` wrote |
| `string->number` of a string with whitespace | `"\n100"` gives `100` | §6.2.7: `#f` for what isn't the notation of a number |
| `string->number` of a real, a sign and an exact 0, with no `i` | `"1-0"`, `"1+0"` and `"1.5-0"` give the real part | §6.2.7: `#f`, since `<complex>` needs the `i` (`"1-0i"` is 1) |
| `char-upcase` of `ß` | `ẞ` | §6.6: Unicode's simple case mapping, which has none for `ß` |
| `string-downcase` of `Σ` before a non-letter | `"Σ#"` gives `"ς#"` | §6.7: Unicode's full lowercasing, whose Final_Sigma needs a cased letter before it |
| `display` of a list with characters or strings, or of a symbol like `\|a b\|` | writes them as `write` does | §6.13.3: as if by `write-char` and `write-string`, symbols not escaped |
| `write` of `(string->symbol ".5")` or `".3."` | `.5`, `.3.`, which don't read back as those symbols | §6.13.3, §2.1: `\|.5\|`, `\|.3.\|` |

Not bugs, but avoided: what `(+ -0.0 0)` is (R7RS doesn't say whether an
exact 0 is an identity there), what an exact 0 times a flonum is (§6.2.2: it
may be exact 0, chibi-scheme's, or the inexact product, ours: `(* 0 1.5)` is
0.0 and `(* 0 +inf.0)` +nan.0; the generator multiplies flonums only by
flonums), the magnitude of a complex number whose squares overflow
(chibi-scheme's `(magnitude 1e300+1e300i)` is `+inf.0`, ours hypot's
`1.4142135623730952e+300`; R7RS doesn't fix the accuracy), which of `-0.0` and `0.0` `max` and `min` of
flonums return (chibi-scheme the first; ours `0.0` and `-0.0`, as IEEE
754-2019's maximum and minimum), and loops of 10^5 calls through `call/cc`,
which take chibi-scheme minutes (it copies its stack on each capture).

Also avoided: the transcendental functions of flonums (`exp`, `log`, `sin`,
..., `expt` of flonums), since R7RS §6.2.6 doesn't fix their accuracy. #230's
follow-up, `(exp 1)` here an ulp above the nearest flonum, which chibi-scheme
gives, was looked into (design.md D1, "Transcendental functions"): ours are
fdlibm's (`StrictMath`), the same digits on every platform, launcher and tier,
and fdlibm's `(exp 1)` is `2.7182818284590455`. Neither side is always the
nearest: on a sample, fdlibm's `exp` isn't in 9% of cases, and chibi-scheme's
`(asin 0.5)` isn't on macOS. So comparing them would only find which library
rounds a given argument better.

## Campaigns

`//tests/fuzz:fuzz_campaign` runs the long campaigns on the executors, only
when named (they are `manual`): a test per mode and seed,
`fuzz_campaign_<mode>_<seed>`, and one per mode, `fuzz_campaign_<mode>`. Each
seed is 10,000 programs, 10 a file: seeds 1001 to 1005 with the defaults, and
1006 with deeper programs that write more cases (`--depth 7 --cases 12`). A
test's shards split them into whole files, 500 programs a shard, or 250 for
the modes with the detailed assertions, whose files get `--timeout 600`
(compiling every procedure at once can take a file minutes). A shard
minimises what differs, but not a timeout, whose every smaller program could
take as long, and fails with the command that runs the file again: `bazel run
//:r7rs -- fuzz --seed S --start N --count 10 --batch 10 ...`. Its log has the
minimised program; the program files are in its outputs when they are
downloaded. A shard is cached on its inputs, so a campaign runs again when the
generator, the driver or the implementation changes.

| Date | Commit | Modes | Programs | Wall time | Mismatches |
|---|---|---|---|---|---|
| 2026-12-07 | `8691faa` (M14-12's branch, on `60114a9`) | `interp`, `torture`, `torture-owned`, `native` | 60,000 each: seeds 1001 to 1006, 10,000 each | 8 minutes, the 720 shards 50 at a time; a shard 20 s to 90 s | none |
| 2026-12-07 | `9b92e03` (M14-12's branch, on `d6daf97`, with #350's compile modes) | the same four | 60,000 each, as above | a shard 7 s to 100 s | none |
| 2026-12-07 | `9b92e03` | `compile` | 59,190: seeds 1001 and 1002 10,000 each, 1003, 1004 and 1006 9,750 (a shard each lost, below), 1005 9,940 | 2 hours 4 minutes for the run of all five modes; a shard 2.5 to 15 minutes, and 20 to 60 minutes when it minimises | 2 (below) |
| 2026-12-07 | `5559945` (`main`, with #357's and #359's workarounds) | `compile`, on this Mac | 1,020: the four shards lost above (1003's 250 to 499, 1004's 3750 to 3999, 1005's 5750 to 5999, 1006's 3250 to 3499, `--depth 7 --cases 12`) and the two batches that failed (1002's 9000 to 9009, 1005's 5930 to 5939), with `--timeout 600`; with the 59,170 clean programs above, 60,000: 10,000 a seed | 5 minutes 20 seconds, a shard 1 to 1.5 minutes | none (on #357's branch, 1003's 410: the third failure, below) |

The campaigns before the first each stopped at a mismatch, resolved before the
next (the seeds that found them are among the 60,000 above):

- **seed 1001, program 5068** (`interp`, `compile`, `native`): `(min 725.7 (*
  -inf.0 0.))`, a NaN, which chibi-scheme's `min` drops. Its row above was
  there, but the generator still made NaNs from flonum products; now no
  argument of `max` or `min` is a NaN. The minimiser drifted to `(*
  -1234567.875 0)`, `0` and `-0.0`, which R7RS leaves open: it now keeps no
  smaller program whose only difference is an exact 0 written as `0.0` or
  `-0.0`.
- **seed 1002, program 5946** (`interp`, `native`): `(string->number "1-0")`
  is 1 in chibi-scheme; a row above, and the generator's `string->number`
  stays clear of a sign before a 0.
- **seed 1005, program 4756** (`interp`, `native`): `(- (/ 10 (- (expt 2 63)))
  -15/4)`, chibi-scheme's arithmetic on a negative ratio over 2^62; its row
  above, and the generator's `/` makes no ratio over 2^62.
- **seed 1003, program 7821** (every mode but `compile`, as a timeout of
  chibi-scheme's, and ours): a generator bug. A `string-for-each` over a
  string of 25 characters squared an exact rational accumulator each time,
  2^25 times its digits; a loop's rational accumulator is now bounded, as its
  integer one was.
- **seed 1004, program 9564** (every mode but `compile`): a driver bug. The
  string `"-7/-1"` (`string-copy!` of `"-7/11"`'s `-` to its index 3) looked
  like chibi-scheme's ratio over 2^62, and the driver rewrote chibi-scheme's
  output to `"-7/1"`. It now rewrites only ratios over 2^62
  (`//tests:fuzz_driver`).


The `compile` campaign before #350 hung on about one file in 80: a deadlock in
Truffle 25.6, which the compile modes now avoid (docs/upstream.md, "On-stack
replacement that splits a call, with synchronous compilation"); with the
workaround, no file of the campaign above hung.

### The `compile` campaign's failures

Three files failed in `compile` only (the other modes and chibi-scheme
agree), each a Truffle behaviour that compiling every procedure at once
reaches; each is now worked around or recorded in design.md, and every
program of the campaign has run clean in `compile` (the row above). The
minimiser couldn't reduce the first two: any difference counts, so it drifted
to `(case 'a)`, a clause-less `case`, which we reject and chibi-scheme
accepts, and minimising them took the shards past their timeouts. They were
reduced with the reducer keeping only programs that fail the same way.

- **seed 1002, programs 9000 to 9009**: "Deopt taken too many times". A
  frame suspended with an operand on its operand stack that an operation
  reads unboxed once quickened: the Bytecode DSL reconciles a resumed frame's
  locals with the current quickening, not its stack operands, so its
  compiled continuation root deoptimized on every such frame. The compiler
  now holds such an operand in a local across the call (#356, #357; design.md
  "Continuations", "A resumed frame's stack operands"; docs/upstream.md, "A
  resumed frame's stack operands keep their old tags";
  `ResumedOperandRecompilationTest`).
- **seed 1005, programs 5930 to 5939**: "Deopt taken too many times" in
  `call-with-values`, an argument-type profile that only compiled code meets
  (`raise-continuable`'s call of `%with-handlers`, cut off from the inlining
  as recursive, passes `()` where the profile holds a pair). Reduced to ten
  lines; not worked around, as the levers are engine-wide, and the batch no
  longer reaches it on `main` (#356; design.md "Calls and tail calls", "An
  argument profile only compiled code meets can cycle").
- **seed 1003, program 410** (found running the lost shard again): an
  internal error, "a capture's segments were added to after it was
  completed". A target compiled before any of its calls returned in the
  interpreter never checks its return-type profile, which such a call can
  still set: `%call-with-prompt` was taken to return a capture. The compile
  modes now run without return-type speculation (#358, #359; design.md
  "Calls and tail calls", "A return-type profile set after its callee's
  compilation"; docs/upstream.md; `ReturnProfileTest`).

Four shards hadn't finished: 1004's 3750 to 3999, killed by the executor's
out-of-memory killer; 1003's 250 to 499 and 1006's 3250 to 3499, with no
result when the run ended; and 1005's 5750 to 5999, which timed out
minimising after 190 programs. Run again here, each finished in one to two
minutes; under `/usr/bin/time -l`, 1004's largest process peaked at 2.0 GB,
the others' at 0.55 to 1.1 GB. A shard runs four JVMs at a time with no heap
limit, each defaulting to a quarter of the machine's memory, which is the
likely cause; the kill wasn't reproduced.
