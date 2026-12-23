# Benchmarks

The two standard R7RS benchmark sets, vendored read-only, and run by
`bazel run //:r7rs -- benchmark` (plan.md M5-01):

- `r7rs-ecraven/`: ecraven's r7rs-benchmarks, 57 programs, the set behind
  the published comparison at https://ecraven.github.io/r7rs-benchmarks/.
- `r7rs-larceny/`: Larceny's `test/Benchmarking/R7RS`, which ecraven's set
  was taken from: the same programs with Larceny's inputs, plus 16 for the
  R7RS Red Edition libraries, 73 in all. The Red Edition programs are out of
  scope (our target is R7RS-small, as for the conformance suites) and stay
  listed under Failures.

Each directory's README gives its upstream, commit, authors, license and the
command that re-vendors it. `postlude.scm` (ours) and the driver in
`tests/harness/bench.py` run them.

## Running

```
bazel run //:r7rs -- benchmark ecraven:fib       # one program, with the JIT
bazel run //:r7rs -- benchmark 'ecraven:*'       # every program, each in a JVM of its own
bazel run //:r7rs -- benchmark 'larceny:*' --mode=interpreter
bazel run //:r7rs -- benchmark ecraven:fib,tak --json results.json --mode='*' --iterations=10 --warmup=5
```

Options (anything else is a JVM argument):

| Option | Default | |
|---|---|---|
| `--mode=` | `jit` | `jit` (Graal, background compilation), `interpreter` (`engine.Compilation=false`), or `*` for both |
| `--iterations=N` | 3 (`jit`), 1 (`interpreter`) | how many times the JVM runs the suite's harness |
| `--warmup=N` | 1 (`jit`), 0 (`interpreter`) | how many of those iterations are warmup |
| `--count=N` | the program's | the count in the program's `.input` file: runs of the benchmark per iteration, except for `array1`, `equal` and `parsing`, which run the harness once and loop on the count themselves |
| `--timeout=SECONDS` | none | kill the JVM after this long |

Our JVMs run with `-Xmx2g` (Heap, below); a JVM argument such as `-Xmx8g`
comes after it, and wins.

`--count=1 --iterations=1` checks every program quickly: the check is the
same, only the timing loop is shorter. With the programs' own counts, one JIT
iteration of ecraven's set takes about half an hour of JVM time (November
2026, on a 16-core Apple M-series machine), so `ecraven:*` with the
defaults takes about an hour and a half. The interpreter is about 10-40 times
slower, and Larceny's inputs are larger: one run of its `takl` takes over
eight minutes with the JIT, and neither its `takl` nor its `ntakl` finishes
one run within an hour in the interpreter (so use `--timeout` there).

## What a run does and measures

A program is built the way each set's upstream `bench` script builds it, with
`postlude.scm` in the place of an implementation's postlude:

- ecraven: `<program>.scm`, `common.scm`, the postlude,
  `common-postlude.scm` (which calls `(run-benchmark)`).
- Larceny: `<program>.scm`, `common.scm` up to its final `(main)`, the
  postlude, then `(main)`. ecraven's `common-postlude.scm` is that same split.

The JVM runs it with `scheme.launcher.SchemeMain` in a fresh working
directory (with `inputs` linked to the set's and an empty `outputs`, which
programs read and write), with `inputs/<program>.input` on standard input, as
`bench` does. So with the JIT it also gets the launcher's JIT warm-up on a
thread of its own (design.md D17, plan.md M8-03), as a user's run does.

Each program calls the suite's harness, `run-r7rs-benchmark`, once: it times
`count` runs of the benchmark with `current-jiffy`, checks the last result,
and prints `Elapsed time: <seconds>` or `ERROR: returned incorrect result`.
The postlude wraps it so the one JVM calls it `--iterations` times. So:

- the first iteration is the number ecraven's tables report (one call in a
  fresh process, startup excluded), and
- the iterations after `--warmup` measure the code once the JIT has compiled
  it.

It prints every iteration's time (ms) and the mean after the warmup, and the
JVM's peak RSS and heap after GC (Heap, below); with `--json FILE`, it also
writes them, per program and mode (`times_ms`, `warmup`, `rss_mb`, `heap_mb`,
`committed_mb`, `gcs`, `gc_ms`). `--live-every=SECONDS` also measures the
live heap (`live_mb`), with a full collection that often, so the times of
such a run aren't comparable.

A benchmark fails when the JVM exits nonzero, prints `ERROR:` (a failed
check, or an uncaught Scheme error), or prints fewer `Elapsed time` lines than
iterations. Its standard error is read apart from its standard output, so
that nothing written there (such as the engine's log) can split one of the
harness's lines. The command then names it and exits 1, after running the rest.

## Heap

Our benchmark JVMs (`benchmark`, `bench-report` and `bench-check`, all but its
`startup`, which runs the launcher as a user does) run with `-Xmx2g`
(`BENCH_HEAP_VM_ARGS` in `tests/harness/bench.py`), and the launcher's
collector, the serial one (below; plan.md M8-02, M8-05).

Why a fixed maximum: without one, the JVM's is a quarter of the machine's
memory (32 GB on the 128 GB machine of the M7 report), and G1 grows the heap
for as long as collections take more than its target share of the time, so an
allocation-heavy program's peak RSS follows the machine and the collector's
ergonomics, not the program. The M7 report's largest (JIT, at its counts, 3
iterations; RSS in MB, M8-02, on a 16-core Apple M3 Max with 128 GB of memory):

| Program | Live heap | Default heap | `-Xmx4g` | `-Xmx2g` | `-Xmx1g` | `-Xmx512m` |
|---|--:|--:|--:|--:|--:|--:|
| `nboyer` | 300 | 13,576 | 3,295 | 2,551 | 1,604 | 1,028 |
| `sboyer` | 112 | 9,303 | 2,197 | 1,974 | 1,414 | 1,002 |
| `paraffins` | 445 | 6,070 | 3,204 | 2,437 | 1,598 | 1,102 |
| `graphs` | 32 | 3,991 | 1,700 | 1,801 | 1,159 | 872 |
| `ack` | 16 | 3,738 | 1,661 | 1,721 | 1,072 | 762 |
| `fib` | 7 | 1,573 | 1,580 | 1,577 | 977 | 674 |

The times were the same from the default down to `-Xmx1g`, within the
run-to-run noise of single runs (about ±15% here), and in four interleaved
pairs of `nboyer` runs, `-Xmx2g` was a little faster (7.5-8.1 s first, 7.0-7.2
s second, against 8.7-9.2 and 7.9-8.4); at `-Xmx512m`, close to its live heap,
`paraffins` took 40-60% longer. What the programs keep alive is
what they compute: `nboyer`'s and `sboyer`'s terms (12.8 and 4.6 million
pairs of 24 bytes at their peak) and `paraffins`' radicals (5.2 million pairs
and as many vectors). Between iterations it falls back to the 7 MB of the
runtime and the standard libraries, so nothing is retained from one to the
next; nor is anything after a deep recursion (`ack`), whose pending frames,
spilled to the heap, are freed as it returns.

The maximum is 2 GB, not 1, because two programs keep about a gigabyte alive:
ecraven's `earley`, 1.1 GB (47 million pairs: its 2.7 million parses), the
most of its set (the committed report's live heap; then `paraffins`, 0.49 GB,
`mperm`, 0.45 GB, and `nboyer`, 0.36 GB; the median is the runtime's 7 MB),
and Larceny's `nboyer`,
whose input is larger (size 6), 0.9 GB. `earley` takes as long at `-Xmx2g` as
with the default heap (4.2 s first, 3.0 s steady, two runs each), with an RSS
of 2.6 GB against 9.9 GB. A JVM argument after the command's own
(`benchmark ecraven:nboyer -Xmx8g`) overrides it.

The rest of the RSS is the JVM's: about 0.2-0.6 GB of the GC's data
structures (about 5% of the heap), compiled code, class metadata and the Graal
compiler's own heap (libgraal), and the heap's young generation, which G1
sizes up to 60% of the heap and touches in full between collections, however
little survives: so `fib`, with 7 MB live, has an RSS of 1.6 GB at `-Xmx2g`.
Each of the JVM's JVMCI compiler threads has a libgraal heap of its own, so the
launcher starts 4 host compiler threads instead of the 12 the JVM would on a
16-core machine (design.md D17, "The launcher's JVM"), which took the 24
programs' median peak RSS from 1108 to 1050 MB and their first iteration to
0.96 times. The benchmarks run `//:launcher_runtime`, without the AOT cache
`bazel-bin/scheme` starts with, so neither the report nor `bench-check`'s
`startup` includes it.

The collector is the launcher's, the serial one (`-XX:+UseSerialGC`,
design.md D17 "The collector", plan.md M8-05), so that the report times what a
user runs; a JVM argument that chooses another (`-XX:+UseG1GC`) replaces it.
Until M8-05 it was G1, the JVM's default, which the table above measured:
with the serial collector the young generation is a third of the heap, so
`fib`'s RSS at `-Xmx2g` is about 0.9 GB instead of 1.6. On 24 of ecraven's
programs at the report's counts the serial collector took 0.82 times G1's
time (geometric mean, first iteration and steady state alike) and 0.70 times
its peak RSS; `nboyer` took 1.7 times as long, with 6 s of single-threaded
pauses copying its young survivors (design.md has the numbers).

`bench-check`'s thresholds (Thresholds, below) are measured with `-Xmx2g` and
the serial collector, at M9's exit, as at M8's; those of M7-03 were G1's with
the default heap, and that change moved several baselines by half (`tak` 0.46
times its M7-03 baseline, `equal` 0.54, `cpstak` 0.57).

How each number is measured:

- **Peak RSS**: the process's maximum resident set size (`wait4`), as for
  every implementation.
- **Heap after GC**: the most the heap held right after a collection, from
  the JVM's GC log (`-Xlog:gc:file=...`, one line per pause, `before->after(committed)`),
  in the timed run itself, at no cost. It is at least the live heap, and often
  well above it: a young collection leaves the old generation alone, and G1
  looks for the old generation's garbage only once the heap is 45% full, so
  `nboyer`'s heap after GC reaches 1.1-1.3 GB at `-Xmx2g`, for 300 MB live.
- **Live heap**: `jcmd <pid> GC.class_histogram`, which collects the whole heap
  before it counts, so its total is exactly what is reachable; the largest of
  those taken every `--live-every` seconds. Each is a full collection, so this
  is a run of its own, whose times aren't used, and a peak between two samples
  can be missed.

## Comparative report

`docs/benchmarks.md` (plan.md M5-02) compares us with the other R7RS
implementations nixpkgs has, on ecraven's set, the way his published tables
do. `nix develop .#bench` is the default shell plus Chez Scheme (with
chez-srfi), Racket, Chicken (with the r7rs egg), Guile and Gauche; chibi is in
both. Our native launcher is a column too, so build it first, here and for
this machine (design.md D17). One command then runs everything and writes
the page and its data (`docs/benchmarks.json`):

```
bazel build //:scheme-native
nix develop .#bench --command bazel run //:r7rs -- bench-report --note "quiet machine"
nix develop .#bench --command bazel run //:r7rs -- bench-report --benchmarks fib,tak --scale 0.1   # a quick look
bazel run //:r7rs -- bench-report --render-only   # rewrite the page from the JSON
```

Each other implementation runs as upstream's `bench` script runs it: the
program is `cat <Impl>-prelude.scm <program>.scm common.scm
<Impl>-postlude.scm common-postlude.scm`, compiled with the script's
`<impl>_comp` command and run with its `<impl>_exec` command (the report lists
them), with the `.input` file on standard input, in a fresh process. The
number is the one the harness prints, as in ecraven's tables: startup and
compilation excluded. We don't vendor the preludes and postludes or
anything else the other implementations need (`r7rs-ecraven/README.md`); the
command downloads them, pinned, into `bench/.cache/` (gitignored):

- the preludes and postludes, from ecraven's repository at the commit in
  `r7rs-ecraven/benchmarks.tsv`;
- for Chez, ecraven's R7RS libraries for Chez Scheme
  (`ecraven/chez-scheme-libraries`, which his script names with `--libdirs`).
  They predate Chez 10, which added `vector-copy!` and `vector-append` to
  `(chezscheme)`, so each library is patched to leave out of its
  `(chezscheme)` import what it defines itself;
- for Gauche, SLIB, which its postlude imports;
- for Racket, the `r7rs` package, which its prelude's `#lang r7rs` needs.

We run three ways, each a column (`--implementations` keys `jit`, `native`
and `interpreter`): the launcher's JVM with the Graal JIT, the native
launcher (`bazel-bin/scheme-native`, docs/usage.md "Native image", or
`--native FILE`), and the JVM with compilation off. Both with a JIT run the
harness `--jit-iterations` times in one process: the first is the comparable
number, the best of the rest the steady state. The native launcher also has
the first iteration with its startup and exit ("native with startup": the
process's wall time, less the later iterations), since it starts in about
10 ms where the JVM takes over half a second; the others' numbers, like
ecraven's, leave startup out. It runs with our JVMs' `-Xmx2g` (Heap, above),
given as its option `--vm.Xmx2g`, with the collector it was built with:
native-image's serial one by default, or G1 (`--//:native_gc=G1`, design.md
D17). Without the executable, the column says it wasn't run.

Our JVMs' memory is measured three ways (Heap, above): the peak RSS, as for
every implementation; the heap after GC of the timed run; and the live heap,
from a second run of each program with the JIT, untimed, whose whole heap is
collected every `--live-every` seconds (0.5; 0 skips that run). The native
launcher's is measured the first two ways: its heap after GC comes from the
lines its `-XX:+PrintGC` writes to standard error (kept apart from the
program's output; the serial collector's and G1's, which `//tests:bench_gc`
checks), and it has no `jcmd` for the live heap.

Options: `--benchmarks` and `--implementations` choose rows and columns;
`--scale F` runs every program `F` times its count on every implementation
(the Count column says so); our interpreter runs `--interpreter-scale` (0.1)
times that again, its time scaled back up and marked; our JIT's JVM and the
native launcher run the harness `--jit-iterations` (3) times, the first being
the comparable number and the best of the rest the steady state; `--native`
names the native launcher; `--timeout` (300 s, ecraven's `CPU_LIMIT`) kills a
run (our JIT's and native launcher's once per iteration), and
`--interpreter-timeout` our interpreter's (ten programs have a count of 1,
which no scale reduces). Implementations take turns per program, in a
rotating order, so a machine whose load changes during the run affects them
evenly. The report also gives the machine's 1-minute load average, read every
second while each implementation runs a program (M13-01): the Time table's last
column is the lowest and highest it read during the program's runs, a time
measured while it passed 10 (the load rule, Thresholds below) is marked ‡, and
Conditions gives it at the start, the most during a run, and at the end. The
machine is shared, so run it while it is quiet, as for `bench-check`, and say
how loaded it was with `--note`.

One run per program leaves the load in the numbers: at M13's exit, re-running
ten programs three times showed most of their slowdowns were the load's
(plan.md M17-13). `--rounds N` (1) runs our columns' programs (`jit`, `native`,
`interpreter`) N times, in rounds, and reports each time's median (of two
middle ones, their mean): the first round runs every program on every
implementation, as above; each later one runs every program again on ours
alone, in an order rotated one further, so that each of our columns' runs of
a program are minutes apart. The other implementations run once, in the first
round. Our first iteration, steady state and native with startup are each the
median of the rounds' own; memory, and the live heap (measured in the first
round alone), are the first round's. A program that fails in a round isn't run
again on that implementation, and the failure is its result. `--reruns N` (3
with more than one round, else 0) runs a run of ours again, at once, while the
1-minute load passed 10 during it, up to N times; the last run counts, so a run
that never got a quiet one keeps its ‡. Conditions say how many rounds there
were, how many runs were re-run, and how many never got a quiet run. With one
round and no re-run the report is as without the options. Both fail with an
error with `--render-only`, or with none of our columns chosen.

```
nix develop .#bench --command bazel run //:r7rs -- bench-report --rounds 3 --scale 0.1 --interpreter-timeout 60
```

How long it takes: the committed report (`--scale 0.1 --interpreter-timeout
60`, every program) took 84 minutes on a 16-core machine shared with other
agents (80 on a quiet one, before the native column), most of it chibi's and
our interpreter's timeouts and the programs whose count is 1;
twelve programs at the same scale take about 25 minutes. With the programs'
own counts, expect several hours. The live-heap run doubles our JIT's share of
that (with one iteration, both of our JIT's runs of every program took 8
minutes at `--scale 0.1`). It runs locally, never in CI (design.md D11).

## Thresholds

`bazel run //:r7rs -- bench-check` (plan.md M5-08) runs a subset of ecraven's set and fails if one of them
is slower than its threshold in `thresholds.json`. It runs locally, not in CI (design.md D11): a
PR that may change performance runs it before it is opened. It is not a `bazel test`: its JVMs
run one after another, with the machine to themselves.

```
bazel run //:r7rs -- bench-check                   # every benchmark of the subset: a table, and exit 1 past a threshold
bazel run //:r7rs -- bench-check fib deriv startup # just those
bazel run //:r7rs -- bench-check --measure --json m.json   # measure only
```

The subset (`_CHECK_CASES` in `tests/harness/bench.py`) has two to four programs per kind of work:
arithmetic (`fib`, `tak`, `fibfp`, `sum`), tail calls (`takl`, `cpstak`), higher-order code
(`mazefun`, `deriv`, `peval`, `browse`), continuations (`ctak`, `fibc`), vectors (`fft`, `pnpoly`,
`triangl`, `puzzle`, `quicksort`), strings, reading and `equal?` (`string`, `parsing`, `equal`),
four of them in the interpreter (`fib`, `tak`, `deriv`, `string`), and `startup`: the launcher
running a hello-world program. Each program gets a workload of a fraction of a second per
iteration: its `.input` file with a smaller count, or, for those whose count is 1, an input of
ours with smaller arguments and their known result (as the "old inputs" in the files' comments).
The program and its check are unchanged.

What is measured: each program runs in a JVM of its own, one after another. A JIT benchmark's JVM
runs the harness 25 times, and its number is the median of the last 10, once the program is
compiled; an interpreter benchmark's runs it 6 times, the median of the last 4. `startup` is the
median wall time of 9 runs of the launcher. A benchmark past its threshold runs again in a fresh
JVM, up to twice (`--retries`), and keeps its best number, so a moment of load or one unlucky
compilation doesn't fail a PR; a regression has to hold over three JVMs.

How thresholds are set: the baselines are measured on the maintainer's Mac (`darwin-arm64`, an
Apple M3 Max), the machine the check runs on, since other machines and other load give other
numbers. Several runs (12 for the committed file), one after another, each give every benchmark a
number. Two thresholds follow, and the check fails past either:

- The threshold on the time: the baseline is the median of the runs, and the threshold the
  largest of 1.4 times the baseline, the baseline plus 4 standard deviations of the runs, and 1.2
  times the slowest run. On one quiet machine the runs agree within a few percent, so it is 1.4
  times the baseline for every benchmark: it catches a slowdown of everything, such as a lost
  inlining.
- The machine-adjusted threshold: a run's machine factor is the median, over its benchmarks, of
  time / baseline (so a few regressed benchmarks don't move it), and a benchmark's adjusted ratio
  its time / baseline / that factor, which takes out load that slows a whole run. The threshold is
  the largest of 1.25 times the runs' median, their median plus 4 standard deviations, and 1.15
  times the largest: 1.25 to 1.3, so a slowdown of one benchmark by about a quarter is caught. A run needs at least 10 benchmarks for a machine factor, so `bench-check fib`
  checks only the first threshold.

So a slowdown of a few benchmarks is caught from about a quarter, but one of everything alike
raises the machine factor, which load would explain too, and is caught only past 1.4 times.

The machine is shared with other builds, so measure and check while it is quiet: in a run made at
a load average of 22 on its 16 cores, most benchmarks took 2 to 4 times as long. The load rule:
a run during which the 1-minute load passed 10 is left out of the thresholds. What is checked
(M13-01): `bench-check` reads the 1-minute load average when each benchmark starts, every second
while it runs (the kernel updates it every 5 s) and when it ends, prints it after the benchmark's
time and in the table's Peak load column, and records it in the `--json` file, per benchmark
(`load`: start, lowest, peak and end) and for the run (`load.max`, the peak of all its readings).
`--update` leaves out a run whose peak passed 10, logs which, and says in the thresholds' note how
many it left out, their peaks, and the peaks of the runs it used; a file from before M13-01
records no load, so it is kept and the note says how many such runs there were. Until M13-01 the
rule read the load only at a run's start and end, so a burst in the middle went unseen: M11's and
M12's exits each threw away a set of runs in which one to three benchmarks took 1.3 to 2.4 times
their median at a load under 10 at both ends. The rule doesn't catch everything the load does: in
M12's discarded set, the load during the runs never passed 9.3.

Don't build in the same workspace while a benchmark runs. Since Bazel 9 (#276), a build or test
there may remove outputs it doesn't need from `bazel-out` and the runfiles, such as the JDK's
`bin/java` that `bazel-bin/scheme` and the benchmark commands start. A `bazel run` command no
longer holds Bazel's lock once its program runs, so a benchmark then fails with `No such file or
directory`. Seen in M12-04, where launchers started from `bazel-bin` while another build ran.
To compare builds, copy their jars and the native launcher somewhere else first, and run them
with the GraalVM in Bazel's external repository.

The thresholds apply on the platform they were measured on (`darwin-arm64`, recorded in the
file). Elsewhere, such as on Linux, `bench-check` still runs everything and prints the table, but
only warns about benchmarks past their thresholds; it fails for a program that fails, a benchmark
without a threshold, or a changed workload. `--enforce` makes it fail past a threshold anyway.

A benchmark whose runs disagree gets wider thresholds: before M7-03, two of the nine runs measured
`cpstak` about 1.3 times slower (adjusted threshold 1.57), since how far background compilation has
got when the measured iterations start varies between JVMs, as for `peval` and `parsing` on GitHub's
4-CPU runners before (plan.md M7-01; with `--engine.BackgroundCompilation=false` the same JVMs agree
within a few percent). In M11's twelve runs, `cpstak` measured 0.83-0.85 times its median in two
(adjusted threshold 1.29), and the rest agreed within 10%; M12-05 re-measured `cpstak` alone (3 runs,
97.7-98.3 ms) once its loop got faster. Small slowdowns are for `benchmark` and the
comparative report, A/B on one machine. `thresholds.json` records each
benchmark's runs, baseline, standard deviation, thresholds
and the workload it was measured on (a changed workload fails the check until it is measured
again), and where, when and at which commit the runs were made.

### Updating the thresholds

A PR that changes performance on purpose (a slowdown it accepts, a speedup that leaves a threshold
far too loose, or a changed workload) commits new thresholds, measured on the platform the file
records, and says in its description which ones moved and why:

```
bazel run //:r7rs -- bench-check --measure --json /tmp/runs/m1.json   # several times, while the machine is quiet
bazel run //:r7rs -- bench-check --update --from /tmp/runs/*.json --note "how loaded the machine was"
```

`bench-check --update` without `--from` measures and updates in one go (`--runs`, default 3).
Either way, the load rule leaves out a run whose 1-minute load passed 10 (above), and fails if it
leaves out every run.

## Where the slowest programs spend their time

What M11's report had as our JIT's slowest programs against the fastest
implementation (plan.md M12-05): in the steady state `pi` 7.5 times,
`cpstak` 6.7, `ray` 6.0, `compiler` 5.6, `graphs` 5.2, `sboyer` 4.8 and
`simplex` 4.3; in the first iteration `chudnovsky` 23.1, `pi` 20.1,
`compiler` 12.5, `matrix` 10.7 and `dynamic` 9.6. Each was profiled on the
JVM, at the report's counts: Truffle's CPU sampler (`--cpusampler`, with
`--cpusampler.Delay` past the first iterations; it attributes compiled code
at safepoints, so a small procedure between two of them can look hot),
`--engine.TraceCompilation` (compilations, deoptimizations,
invalidations), JFR's allocation and execution samples
(`-XX:StartFlightRecording`; the execution samples see the Java code behind
boundaries, such as `java.math`, but not runtime-compiled Scheme code), the
collector's log, and the hottest compilation's final schedule as text
(`-Djdk.graal.Dump=Truffle:1 -Djdk.graal.PrintGraph=Disable
-Djdk.graal.PrintBackendCFG=true`, design.md D1 "Representations chosen
outside loops", what IGV would show). design.md "Calls and tail calls"
has the two changes and their measurements.

Measured interleaved on the maintainer's Apple M3 Max shared with other
agents, the report's counts, 5 iterations in a process, 2 processes each,
`main` at `27b7dd9` (before M12-05) against `1b67af3` (after it; M12-12's
#294 is in it too), the medians; 1-minute load 2.7 to 7.9. The fastest
is M11's report's, to its two decimals. In seconds, first iteration / steady state:

| Program | Fastest | JIT, before | JIT, after | Native, before | Native, after |
|---|--:|--:|--:|--:|--:|
| `pi` | 0.01 | 0.116 / 0.037 | 0.123 / 0.036 | 0.041 / 0.033 | 0.038 / 0.033 |
| `cpstak` | 1.52 | 11.25 / 9.65 | 10.69 / 8.20 | 11.22 / 9.92 | 10.41 / 8.31 |
| `ray` | 0.14 | 0.457 / 0.047 | 0.478 / 0.048 | 0.228 / 0.052 | 0.234 / 0.054 |
| `compiler` | 0.11 | 1.56 / 0.317 | 1.47 / 0.320 | 1.59 / 0.527 | 1.54 / 0.512 |
| `graphs` | 0.42 | 2.51 / 2.12 | 2.05 / 1.67 | 3.21 / 3.16 | 1.92 / 1.72 |
| `sboyer` | 0.53 | 2.97 / 2.52 | 2.92 / 2.38 | 3.29 / 3.26 | 3.32 / 3.22 |
| `simplex` | 0.12 | 0.543 / 0.091 | 0.429 / 0.084 | 0.349 / 0.121 | 0.300 / 0.101 |
| `chudnovsky` | 0.01 | 0.174 / 0.024 | 0.172 / 0.024 | 0.044 / 0.023 | 0.044 / 0.023 |
| `matrix` | 0.06 | 0.619 / 0.252 | 0.654 / 0.238 | 0.581 / 0.297 | 0.572 / 0.312 |
| `dynamic` | 0.11 | 1.09 / 0.261 | 1.12 / 0.267 | 0.991 / 0.401 | 1.04 / 0.414 |

- `ray` and `simplex`: M12-04's flonum comparisons and `exact` (#289);
  both are now faster than the report's Chez Scheme.
- `cpstak`: one trampoline loop, compiled by OSR, performs its 815 million
  tail calls an iteration among five procedures, all inlined. Each
  allocated a closure, an argument array and, until M12-05, the `TailCall`
  (#295): about 10 GB a second, whose young collections are short (0.1 ms
  each, 0.1 s an iteration), so the time is the allocation itself. What is
  left is the closure and the argument array, which cross the loop's back
  edge; Chez allocates the closure only.
- `graphs`: continuation-passing (`fold-over-perm-tree`'s `deeper` and
  `accross`). Two loops' trampolines saw 9 to 12 procedures after their
  first tail call, past the cache of 8, and called every one indirectly
  with Truffle's argument profiling (design.md D17, "The native launcher's
  steady state"); nothing was split, since that cache doesn't report
  polymorphism. A cache of 12 (#297) calls them directly. What is left is
  allocation: argument arrays (53% of JFR's allocation samples, before),
  `TailCall`s returned from calls that aren't inlined (24%) and closures
  (16%).
- `sboyer`: allocation and the collector. About 9 GB an iteration, in
  JFR's samples argument arrays of calls that aren't inlined (59%),
  `TailCall`s returned across them (25%: `rewrite`'s tail call of
  `rewrite-with-lemmas` and `rewrite-args`' of `scons`, in recursive
  procedures that can't all be inlined), `Long`s (12%: `rewrite-count`, a
  global incremented past the box cache) and pairs (4%); its 16 young
  collections an iteration take 0.45 s of 2.45. *Tried:* one mutable
  `TailCall` per context, filled in place of a new one per tail call: no
  allocation where the callee isn't inlined, but stores to a real object
  where it is, which partial escape analysis can't remove: `deriv` 1.3
  times as long, `graphs` 1.08, `sboyer` and `compiler` unchanged (2
  interleaved rounds). Rejected.
- `pi`: `BigInteger` division. 87% of JFR's execution samples are in
  `java.math`, 67% in `MutableBigInteger.mulsub` and `divideMagnitude`,
  the JDK's schoolbook (Knuth) division, which it uses unless the divisor
  has 80 words and the quotient 40 (Burnikel-Ziegler); our code is 9%.
  Guile, the fastest, divides with GMP. Its first iteration (0.11 s against
  0.036) is the interpreter's until the JIT has compiled the loops; the
  native launcher's is 0.038.
  Since M13-06, `quotient` divides by algorithm D on 64-bit digits
  (design.md D1, "Integer division"): the steady state takes 0.65 times as
  long with the JIT and 0.72 natively (GraalVM 25.6), and
  `exact-integer-sqrt`, the JDK's, was then the larger part. Since M17-10 it
  is ours too, in place on 64-bit digits (design.md D1, "Integer square
  roots"): 0.76 times as long again on both.
- `chudnovsky`: likewise `java.math` (55% of the samples, half of it
  division), and 36% our arithmetic behind its boundaries
  (`Arithmetic.real` and `apply`, `SBigInteger.normalize`) and the
  interpreter. Its first iteration is 0.17 s against 0.025 in the steady
  state, and the native launcher's 0.044: the JVM's first iteration
  interprets until the arithmetic is compiled, where the native image's
  interpreter is compiled ahead of time.
  M13-06's division: 0.92 times as long in the JIT's steady state, 0.88
  natively. M17-10's square root, powers of small fixnums and shorter path
  for two exact integers: 0.70 and 0.54 times (design.md D1, "Generic
  arithmetic").
- `compiler`, `dynamic` and `matrix`, first iterations: the interpreter's,
  until the many procedures they run are compiled. `compiler` makes 748
  compilations over three iterations (665 first-tier), 17 s of the compiler
  threads' time, the largest `gen-call` (98 KB of code, 1.0 s); `dynamic`
  306 (9 s), with 14 invalidations and 15 deoptimizations, mostly
  argument-type profiles and uncommon traps that recompile once; `matrix`
  137 (4.9 s). More compiler threads don't shorten them
  (`--engine.CompilerThreads=8`: `compiler` 1.49 s against 1.45, `dynamic`
  1.07 against 1.06, `matrix` 0.75 against 0.63, one process each): it is
  how soon each procedure is compiled, not the queue, and the thresholds
  that decide that were measured in M8-03 (design.md D17, "The JIT
  warm-up": small gains, from experimental options).
- `compiler`, `dynamic` and `matrix`, steady states: flat profiles.
  `compiler`'s largest procedure in the CPU sampler is
  `declaration-value`, 8% (a walk of an association list); its allocation
  is mostly argument arrays (2.3 of 3.7 GB). `dynamic`'s are `equiv!`
  (18%) and `gen-id` (24%, the sampler's attribution: `gen-id` increments
  a global, and 10 million calls of it take 20-70 ms); `matrix`'s its row
  operations (`_-split-`, `_-*-`, `loop`, 17-21% each).

## What got slower over M12

M12's exit (plan.md M13-07) found `bench-check`'s baselines above M11's for
`peval` (86.7 → 95.7 ms), `fibc` (54.1 → 57.6) and `startup` (283.6 →
303.6), and the table above has `dynamic`'s steady state a little slower
after M12-05. M11's baselines were measured at `a7d6f23` (#263), so the
window is every merge after it up to M12's last code, `8fdf238` (#299):
M11's polyglot work (#237, #266-#273), M10-07's literal pairs (#245, merged
at M12's start) and M12's merges (#277-#299).

How it was bisected: a build of every merge in the window that changed
`src/`, `bazel/` or the build files (13 different builds; Bazel 9.3.1's,
#276, and M12-09's, #286, gave jars identical to the merge before, so they
were left out), each copied out of `bazel-out` (the module path's jars,
once the JDK) with the native launcher for five of them, and run with
`bench-check`'s own code (`tests/harness/bench.py`, `_run_check_case`:
fresh JVMs, `-Xmx2g`, the serial collector, the median of the last 10 of
25 iterations) on each copy in turn, in a rotating order, with A/A pairs
(two copies of the same build). `dynamic` ran at the report's count (50),
5 iterations, the best after the first. A run started only while the
1-minute and 5-minute loads were at most 10, and one whose 1-minute load
was above 10 at its end was left out. Two sets on the JVM: 8 rounds at a
1-minute load of 3.8-10 (below), and an earlier 3 rounds at 5.2-10, which
agree except where said; and the native launcher's, 12 rounds of `peval`
at the report's count (200) and `dynamic`, as the report runs them
(`--vm.Xmx2g`, the best of iterations 2-5), at 7.1-9.9. In ms, the median
of the rounds:

| Build | `peval` | `fibc` | `startup` | `dynamic` JIT | `peval` native | `dynamic` native |
|---|--:|--:|--:|--:|--:|--:|
| `a7d6f23` (#263, M11's baselines) | 91.8 | 55.9 | 291.5 | 264.6 | | |
| the same, A/A | 91.7 | 55.3 | 297.0 | 257.6 | | |
| `7e32178` (#237, the polyglot library) | 91.9 | **58.0** | 291.4 | 254.6 | | |
| `1ad17b0` (M11's exit) | 92.4 | 58.0 | 299.8 | 259.1 | 350.4 | 424.0 |
| `e438f3e` (#245, literal pairs) | **95.9** | 58.0 | 300.5 | 266.4 | **368.4** | 417.8 |
| `f4fc307` (#292, before M12-05) | 94.8 | 58.5 | 293.2 | 260.7 | 361.6 | 410.9 |
| `c3908b1` (#295) | 95.1 | 58.3 | 294.6 | 260.0 | 365.9 | 402.0 |
| `1b67af3` (#297) | 94.8 | 58.0 | 296.7 | 264.0 | 357.4 | 406.4 |
| `8fdf238` (#299, M12's last code) | 95.7 | 58.2 | 302.0 | 263.2 | 362.0 | 405.4 |
| the same, A/A | 94.8 | 58.0 | 293.2 | 271.4 | 364.9 | 408.0 |
| `8ce0721` (`main`, M13-02) | 95.4 | 58.5 | 298.0 | 265.9 | | |
| the same, `InliningExpansionBudget=20000` | 102.4 | 54.5 | 299.6 | 260.3 | | |

- `peval`: M10-07's literal pairs (#245), 1.04 times the build before
  (3.5 ms; the earlier set 1.09, 87.6 → 95.3), and natively 1.05 (350.4 →
  368.4 ms at the report's count), and no other step. `peval`
  takes quoted lambda expressions apart and rebuilds them as lists made at
  run time, so the same `car` and `cdr` sites see both classes: in the
  prelude's `cadr` and `caddr` and its own `const-expr?`, both
  specializations are compiled (`cadr` 588 → 728 bytes of code, `caddr` 652
  → 836); return-type profiles that saw one class see two (`s!` is
  deoptimized 8 times instead of 3, invalidated for its profiled return
  type); and the larger callees leave less of the inlining budget (`alpha`
  inlines 46 calls instead of 61). design.md D1 ("Literal pairs are
  immutable") records it as the decision's cost.
- `fibc`: M11's polyglot library (#237), 1.04 times the build before it
  (the earlier set 1.05, 53.6 → 56.0), before M12 but after M11's
  baselines were measured. Nothing on `fibc`'s path does more work
  (removing #237's check from `%continuation-dynamic-env`,
  `Continuation.checkInvocable`, changed neither its compilations nor its
  time: 57.9 ms against `main`'s 58.1 in 10 more rounds, where `a7d6f23`
  took 55.8 and 55.6 and #237 57.8); its compilation inlines less.
  `fibc`'s second-tier compilation now reaches Truffle's inlining expansion
  budget (`compiler.InliningExpansionBudget`, 12,000 by default) sooner
  (`--compiler.TraceInlining`): it inlines 82-85 calls instead of 123
  (`pred` 31 times instead of 61, `addc` 8 times instead of 12, the rest
  left as calls), the same on `main`; the inlining budget
  (`InliningInliningBudget`) at 20,000 doesn't change that. With the
  expansion budget at 20,000 it inlines 123 again and takes 54.5 ms (in
  both sets it ran in), as before #237. Not changed: it is the engine's
  budget for every compilation, and with 20,000 `peval` took 1.07 times as
  long.
- `startup`: no build is slower. In each set the builds' medians are no
  further apart than the A/A pairs' (3.6% here, the A/A 1.9%; the earlier
  set's A/A 5%), in no order of date; but the sets differ: most builds took
  270-277 ms in the earlier set, and 291-302 here. The 7% between M11's
  baseline and M12's is the machine's, not the code's.
- `dynamic`: on the JVM, no step at M12-05's #295 or #297, nor anywhere:
  the builds' medians spread over 255-271 ms and the A/A pairs alone over
  3%. Natively the same: 402-411 ms from #292 to #299, the A/A pair 405
  and 408 (M12-05's 0.401 → 0.414 s and 0.261 → 0.267 on the JVM were 2
  processes each).

## What got slower over M13

M13's exit (#355, plan.md M14-14) re-ran the ten programs furthest from
M12's report three times on one build, and these held against M12's exit:
`read1`'s JIT first iteration 1.50 (bimodal: 0.163, 0.240, 0.241 s),
`mperm`'s 1.28, `scheme`'s JIT steady state 1.18 and native first
iteration 1.13, `paraffins`' native steady state 1.38 (noisy), `maze`'s and
`quicksort`'s native steady states 1.16 and 1.15, and `startup`'s
threshold 6% higher; `chudnovsky` and `compiler`'s JIT steady state weren't
re-run.

How it was measured: each build is a copy out of `bazel-out` of the JDK,
the module path's jars and the native launcher (`scheme-native` and
`libschemevm.dylib`), built from the commit's own source. A JIT run is the
report's command line, built by that commit's own harness
(`Runtime.launcher`: its JVM options, `-Xmx2g`, the GC log, no AOT cache);
a native run is the report's (`--vm.Xmx2g --vm.XX:+PrintGC`). Each run is
a fresh process of 5 iterations at the report's counts (`--scale 0.1`):
"first" is the first iteration, "steady" the best of the other four.
`startup` is one wall time of bench-check's hello-world a run. The builds
ran interleaved, in a rotating order, with A/A pairs (two copies of a
build in each round); each run waited for a 1-minute load of 10 or less,
and a run whose load at its start or end was above 10 is left out. Medians
over the rounds.

First, M12's exit (`d27ae0d`, #304) against `main` (`f6a38c8`), 8 rounds
at a 1-minute load of 3.8-9.8 (1 run left out), `main` / M12's exit, with
the A/A pairs' ratio in brackets:

| Program, column | `main` / M12 | Held? |
|---|--:|---|
| `mperm` JIT first / steady | **1.27 / 1.20** (1.00 / 1.00) | yes |
| `mperm` native first / steady | **1.06 / 1.06** (1.00 / 1.01) | yes |
| `scheme` native first | **1.14** (1.00) | yes |
| `quicksort` native steady | **1.10** (0.99) | yes |
| `compiler` native steady | 1.04 (1.00) | a little |
| `scheme` JIT steady | 0.97 (0.99) | no |
| `compiler` JIT steady | 0.94 (0.92) | no |
| `maze` native steady | 1.03 (0.97) | no |
| `paraffins` native steady | 0.51-0.62 (0.83) | no: `main` is faster, and both are noisy |
| `chudnovsky` JIT / native steady | 1.00 / 0.92 (0.99 / 1.00) | no (native faster: M13-06) |
| `read1` JIT first | 0.98 (1.22) | no: bimodal in every build |
| `startup` | 1.01 (1.00) | no |

`read1`'s first iteration is about 0.16 s or about 0.24 s, in every build:
M12's exit took the slow one in 3 of 16 runs and `main` in 2 of 16, and a
slow first iteration comes with a fast third (0.068 s against 0.090). M13's
re-runs had met the slow one twice. `startup` (267.6 against 269.1 ms) was
the load, as M13's exit suspected.

Then every merge between them that changed `src/`, `bazel/`, the build
files or the launcher's JVM options (19 builds and the two ends; Bazel
9.3.3's, #346, and M14-13's, #345, gave jars identical to the merge
before, `main` is #357's build, and the tests-only #321, #326, #350 and
#359 were left out), 6 rounds at 1.4-9.4
(3 runs left out). #334, #333 and #335 have no native launcher: their
native image doesn't build, which #337 fixed. Then 10 rounds of the
steps' neighbours, with A/A pairs, at 1.8-8.8. In ms:

| Build | `mperm` JIT first | `mperm` JIT steady | `mperm` native first | `scheme` native first | `quicksort` native steady | `compiler` native steady |
|---|--:|--:|--:|--:|--:|--:|
| `d27ae0d` (#304, M12's exit) | 481.5 | 319.1 | 2242.5 | 1103.2 | 88.2 | 471.0 |
| the same, A/A | 484.2 | 322.9 | 2246.4 | 997.4 | 90.2 | 465.9 |
| `928c821` (#311) | 481.9 | 320.8 | 2245.7 | 1006.8 | 89.6 | 468.2 |
| `c4bcf4b` (#314, M13-04) | **616.5** | **383.5** | 2258.9 | 1017.3 | 95.0 | 476.2 |
| `92cac7a` (#316, GraalVM 25.6) | 607.6 | 380.5 | **2408.4** | **1159.5** | 97.8 | 477.5 |
| `9bb7276` (#347, M13's last) | 609.8 | 380.2 | 2386.4 | 1115.0 | 97.1 | 482.9 |
| `f6a38c8` (`main`) | 611.5 | 381.0 | 2209.4 | 1131.7 | 95.8 | 485.3 |
| neighbours: `928c821`, A/A | 482.9, 491.1 | 317.5, 319.6 | 2244.8, 2244.3 | 998.6, 1010.5 | 89.8, 91.1 | |
| neighbours: `c4bcf4b` | 604.1 | 380.9 | 2251.6 | 976.1 | 94.2 | |
| neighbours: `92cac7a`, A/A | 609.3, 609.4 | 384.2, 370.0 | 2385.6, 2377.6 | 1144.0, 1143.8 | 97.1, 97.6 | |

- `mperm` on the JVM: M13-04's tail-call request (#314, design.md "Calls
  Truffle doesn't inline"), and only it. Its two halves on `928c821`, 6
  rounds at 2.4-3.6: the request as its argument array 600.6 / 378.6 ms
  (first / steady), the box that keeps a fixnum 485.9 / 329.5, `928c821`
  472.3 / 317.3. Without the half's `MakeTailCall` (a `TailCall` always,
  every consumer as in #314), it is as slow (606.8 / 383.7): the cost is in
  the consumers, `TailCall.argumentsOf`'s `instanceof Object[]` on every
  call's result, a check of any reference array where `instanceof
  TailCall` was one class compare; it makes `P`'s last-tier code 9% larger
  (10,784 → 11,780 bytes) with the same inlining. But most of the 1.27 is
  the collector's: `mperm` keeps up to 0.45 GB alive and spends 2.5 s of
  its 3.4 in 8 pauses at `-Xmx2g`, and #314 moved where its full
  collections fall. The five iterations' total is 0.97 times what it was
  (3.45 → 3.33 s in the neighbours' rounds; iterations 3 and 5 faster,
  1 and 4 slower). With a young generation that never fills
  (`-Xmx24g -Xmn20g`), 8 rounds at 2.4-3.2, the computation alone is 1.04
  (steady 197.3 → 206.4 ms, the A/A pair 206.4, 206.4; first 270.3 →
  285.4). Measured and not kept: `argumentsOf` checking the exact class
  (`getClass() == Object[].class`, every request array being a
  `MakeTailCall`'s), on `main`, 6 rounds with A/A pairs at 1.4-9.7: the
  computation back to 200.6 ms, and `quicksort`'s native steady state 0.91
  to 0.94, but `fibc`'s JIT steady state 1.04 to 1.05 (A/A 1.00) and
  `sboyer`'s native first iteration 1.03 to 1.04, and at `-Xmx2g` it moved
  `mperm`'s full collections into every iteration (steady 691.5 ms, the
  total 1.07 times `main`'s). Left to M17-06, whose calls this check is on;
  how much a collection's placement decides `mperm`'s two numbers is
  M17-13's (the report's noise).
- `mperm` natively: GraalVM 25.6 (#316), 1.06 on every iteration (the
  total 7.79 → 8.25 s), and no step of ours. Natively too it is the
  collector's program (M17-08, which lists it).
- `scheme`'s native first iteration: GraalVM 25.6 (#316), 1.14 (about
  1,000 → 1,140 ms), its steady state unchanged. The splitting change
  (GR-79412, design.md D11 "GraalVM 25.6"): in a run with
  `--engine.TraceCompilation`, 112 split call targets instead of 69, 12 of
  them, copies of `gen-combination-2`'s closure (the interpreter's
  two-argument call, `scheme.scm` line 795), invalidated during its warm-up
  where 25.5 invalidated none, and 159 first-tier compilations instead of
  134. On the JVM, with more compiler threads, the first iteration didn't
  change (1.00). M17-02 measured it without splitting: 0.87 times, and its
  steady state 1.19 times, so splitting stays.
- `quicksort`'s native steady state: no one step. The builds' medians are
  88-98 ms and move with each native image, `928c821` 90 and `c4bcf4b` 94
  next to each other, and the exact-class check above took `main` from 100
  to 91-94: part of it is #314's check, as `mperm`'s is (M17-06).
- `compiler`'s native steady state: 1.03, spread over several merges
  (466-471 ms to M13-04, 476-478 at #314 and #316, 479-486 after), none a
  step past the A/A pair.

No code changed, so no threshold was re-measured.

## `compiler`, `matrix` and `dynamic`

M12's report had these three among the slowest in the steady state (×fastest: `compiler`
5.8 on the JVM and 7.0 natively, `matrix` 4.3 and 5.3, `dynamic` 2.4 and 3.6), and the native
launcher's steady state behind the JVM's on all three (plan.md M13-08). What their steady
states run, the two changes kept, and what was measured and not kept.

### What the hottest compilations do

The hottest procedures are the CPU sampler's on the JVM (`--cpusampler
--cpusampler.Delay`, past the first iterations, at the report's counts). Each one's last-tier
compilation was read as its final schedule, as text (`--vm.Djdk.graal.Dump=Truffle:1
--vm.Djdk.graal.PrintGraph=Disable --vm.Djdk.graal.PrintBackendCFG=true`, with
`--vm.Djdk.graal.MethodFilter=*name*` to keep to those procedures). For each one, what is
left in the schedule was counted: calls that weren't inlined (`OptimizedCallTarget.callBoundary`),
calls behind a `@TruffleBoundary`, allocations (`new_instance`, `new_array`, each with its Scheme
position and the operation that makes it) and loops.

- `matrix`: `zebra`'s `_-*-` loop (24% of the samples), `zulu`'s `_-split-` (19%),
  `make-row->func`'s `do` loop (14%), the row reduction's `fold` callback (13%) and the
  in-row-space test's `_-*-` (10%).
  - `_-*-` (6,800 nodes) inlines `zulu` and the continuation it is passed. Left in it: 11
    calls, 30 argument arrays and 26 other allocations (the continuation's closure, the
    partitions' pairs, and the arrays of the tail calls made through the trampoline's loop).
  - `_-split-` (760 nodes) is a loop that conses. It makes 5 allocations, two of them `Long`s:
    a fixnum argument boxed into the array of the loop's tail call.
  - The `fold` callback (1,900 nodes) inlines `map`'s loop, the row's arithmetic (`coef-+`,
    `coef-*`, `reduce`, `mod`) and their tail calls. `map` was given two lists, and its loop
    for several lists called the procedure through `apply`: a list and an argument array for
    each element, behind the boundary (`Lists.toArray`, `ArrayList`, `Apply.tailCall`), 7% of
    the native steady state's samples.
  - A chain of tail calls (the callback's `coef-+`, then `reduce`, then `mod`) keeps its first
    request virtual. The later ones go through the trampoline's loop, so their arrays are
    allocated and their fixnums boxed (design.md "Calls and tail calls").
- `dynamic`: `ast-gen` (19%), `find!` (13%), `link!` (9%), `gen-id` (9%), and a type
  constructor's closure (7%).
  - `ast-gen` (14,100 nodes) is a `case` of 26 clauses over the syntax operators, each building
    nodes and calling the type checker's constructors. Left in it: 58 calls not inlined (the
    inlining budget), 96 instance allocations and 54 array allocations. Its variable clause
    looks the name up with `assv` in `dynamic-top-level-env`, an association list that grows
    with every definition read, a walk behind the primitive's boundary
    (`ListVectorPrimitives.Member.find`).
  - `find!` is a non-tail recursion (path compression): a call per level, not inlined past the
    recursion depth, each with its argument array. `link!` and `gen-id` are small: pair reads
    and writes, and `gen-id`'s global counter (a `set!` of a global, and a `Long` for each new
    value).
  - `equiv!` maps itself over two lists of type arguments (`(map equiv! (type-args tv1-def)
    (type-args tv2-def))`), through `apply` too.
- `compiler`: `declaration-value` (10%), `ofile-comment` (5%), `write-block` (5%), then a flat
  tail. `gen-call` is 22% of the time, with its callees.
  - `declaration-value` (590 nodes) is two nested loops over association lists, with a `memq`
    in the inner one, compiled tight: one allocation and no calls. The time is the walk.
  - `ofile-comment` and `write-block` write the assembly listing. `asm-display`'s `(eqv? obj
    char-newline)` compares with a global, which the compiler can't turn into `eq?`, so it ran
    the `eqv?` primitive's boundary each time (4 such calls in each compilation). They also call
    `apply string-append` and `number->string`, and assign globals with `set!` (10 writes, each
    checked against the cell's assumption).
  - `gen-call` (18,800 nodes) keeps 151 calls not inlined and 107 argument arrays. It is the
    largest compilation of the three programs, at the inlining budget's limit.

### Kept: `map` and `for-each` over two lists, and `eqv?` in compiled code

- `map` and `for-each` have a loop for two lists, which calls the procedure with two
  arguments. Three or more lists still go through `apply`, in procedures of their own
  (`%map-lists`, `%for-each-lists`), so that `map` stays within Truffle's splitting limit
  (`CallSiteTest.mapAndForEachFitTheSplittingLimit`: with all three loops in it, `map` was 109
  nodes, over the limit of 100). `ListVectorTest.mapAndForEachByListCount` checks one, two,
  three and four lists, the shortest list, the errors and a re-entered continuation.
- `eqv?` of operands the compiler doesn't know compares the same object, two characters and two
  fixnums in compiled code. Everything else goes behind the boundary as before
  (`EqualTest.eqvOfOperandsNotKnownToTheCompiler`).

Measured interleaved: `main` (`92cac7a`, before the changes), an A/A copy of it, `map` alone, and
both changes, together with the variants below. That is 6 rounds in a rotating order, one
process per run, 5 iterations at the report's counts (`compiler` 200, `matrix` 250, `dynamic`
50), `-Xmx2g` (the native launcher `--vm.Xmx2g`). The 1-minute load was read at the start of
each run and every second while it ran; the 249 runs kept stayed at 6.6-9.9, and the 3 runs that
passed 10 were left out. `main` in seconds, steady state (the best of iterations 2-5) / first
iteration; the others the medians of each round's ratio to `main`:

| | | `main` | A/A | `map` | `map`, `eqv?` |
|---|---|--:|--:|--:|--:|
| JIT | `compiler` | 0.307 / 1.54 | 1.03 / 1.00 | 1.01 / 0.99 | 0.97 / 1.02 |
| JIT | `matrix` | 0.217 / 0.67 | 0.98 / 0.99 | 0.84 / 0.91 | 0.86 / 0.95 |
| JIT | `dynamic` | 0.265 / 1.11 | 1.01 / 1.02 | 0.95 / 0.95 | 0.93 / 0.98 |
| Native | `compiler` | 0.508 / 1.58 | 0.99 / 0.96 | 1.01 / 0.98 | 1.00 / 0.99 |
| Native | `matrix` | 0.244 / 0.60 | 1.00 / 1.00 | 0.85 / 0.88 | 0.84 / 0.87 |
| Native | `dynamic` | 0.396 / 1.00 | 1.00 / 0.99 | 0.86 / 0.92 | 0.85 / 0.95 |

The two-list loop takes `matrix` and `dynamic` 5-16% down, JIT and native, steady state and
first iteration. `eqv?` takes `compiler`'s steady state on the JVM from 1.01 to 0.97 (an A/A
spread of 1.03) and changes the rest by no more than the A/A pairs.

## Where the first iteration goes

M17-01 (plan.md): where the first iteration's time goes, on the JVM and natively, for the 37
programs whose first iteration in M14's report (#418) is at least twice their steady state on
either launcher (which include the worst first iterations: `pi`, `chudnovsky`, `compiler`,
`matrix`, `dynamic` and `maze`). The geometric means are over all 57 programs.

### How it was measured

`main` at `d53c575` (M14's report's code with M15's SRFI libraries, which no benchmark
imports), its launcher runtime's jars, JDK and native launcher copied out of `bazel-out`. Each run
is a fresh process at the report's counts (`--scale 0.1`), `-Xmx2g` (`--vm.Xmx2g
--vm.XX:+PrintGC` natively), with the report's JIT command line (`Runtime.launcher`, the warm-up
thread on); 3 rounds of five kinds of run, interleaved in a rotating order, every line of output
stamped as it arrived; the medians of the rounds. The 1-minute load was read before and every
second during each run: 1,026 runs kept at 1.3-10.0, and 7 that passed 10 left out and run again.

- *Plain*, JIT and native, 3 iterations: the first iteration and the steady state (the best of
  the other two). Natively, 3 more rounds of all 57 (174 runs at a load of 2.9-6.0), read by a
  process that does nothing else meanwhile: the start-up (to the first iteration's `Running`
  line), the gaps between iterations and the exit (from the last line).
- *Traced*, JIT and native, 3 iterations: `--engine.TraceCompilation` and
  `TraceCompilationDetails` for Truffle's compilations (queued, started, done, unqueued with their
  reason, invalidated, deoptimized), counted up to the end of the first iteration; on the JVM also
  JFR (`jdk.Compilation`, `jdk.Deoptimization`, `jdk.ExecutionSample` every 1 ms,
  `jdk.GarbageCollection`); natively the collector's `-XX:+PrintGC` lines. Its first iteration
  took 1.02 times a plain one's (geometric mean).
- *Sampled*, one iteration: `--cpusampler --cpusampler.ShowTiers=true --cpusampler.Period=1
  --cpusampler.GatherHitTimes=true`, with `--engine.TraceCompilation`. Natively that needs the
  profiler in the image: a library built as `//:schemevm` is, with GraalVM's profiler and JSON
  modules added and `-H:-DeleteLocalSymbols`, used only for these runs. The sampler took the
  JIT's first iteration 1.22 times as long (most programs 1.0-1.1; `divrec` 5.8, whose deep
  recursion it walks), so its shares, not its times, are used. It samples `ack` too seldom to
  count (5% of its time).

How each part is counted:

- *Interpreted, compiled at the first tier, at the last* (T0, T1, T2): the sampler's samples of the
  evaluation thread inside the first iteration, by tier, as shares of the iteration's time. The
  rest is what it doesn't sample: mostly the collector.
- *Why interpreted*: each interpreted sample, by what its procedure's compilation was doing at the
  time (from the same run's trace, and the queue-to-done latency of the traced run): *loop*, a
  procedure entered once whose loop has run past the threshold, which runs interpreted until its
  next call or on-stack replacement (its iterations count towards its compilation every 256 back
  edges, `REPORT_LOOP_STRIDE`, but Truffle queues a procedure only when it is called: `fft`'s
  `loop4` is queued at a count of 16,387 against a threshold of 400, and on-stack replacement waits
  for 100,352 back edges), or an activation entered before its procedure was compiled;
  *queued*, queued or compiling; *threshold*, before its procedure reached the first tier's
  threshold (400 calls and iterations); *cold*, never compiled in the run; *invalidated*,
  after its code was invalidated.
- *The host's `continueAt`* (`SchemeRootNodeGen$CachedBytecodeNode.continueAt`, the bytecode
  interpreter), on the JVM: JFR's samples of the evaluation thread with it on the stack, by how
  HotSpot ran it: its interpreter, C1's code, or libgraal's (a frame compiled while a level-4
  compilation of it was installed and not yet deoptimized); its libgraal compilations ending in
  the first iteration, and their time; the time into the iteration when the first was
  installed (negative: before it began); its traps (`jdk.Deoptimization`).

### The geometric means

Over the 57 programs (M14's report in brackets): the JIT's first iteration 2.60 times its steady
state (2.66), the native launcher's 1.57 (1.57), and the JIT's first iteration 1.40 times the
native launcher's (1.38). Each program's gap (the log of its ratio) is shared among the causes by
the time each adds, and the geometric mean of each share is its factor; the factors multiply to
the gap. The time a cause adds is its time less what the same work takes at the last tier: for
interpreted code, its time times 1 - 1/*r*, *r* the program's interpreter time over its JIT steady
state in the report (at least 5); for first-tier code, 2/3 of its time (first-tier code taken as 3
times as slow as the last tier's; at 2 or 5 times, the factor is 1.14 or 1.24 on the JVM); the
collector's, the first iteration's pauses less the steady state's.

| Cause | JIT: first / steady | Native: first / steady |
|---|--:|--:|
| Interpreted: a loop, until its next call or on-stack replacement | 1.18 | 1.06 |
| Interpreted: queued or compiling | 1.23 | 1.11 |
| Interpreted: below the threshold | 1.11 | 1.03 |
| Interpreted: never compiled | 1.10 | 1.05 |
| Interpreted: after an invalidation | 1.03 | 1.00 |
| First-tier code | 1.19 | 1.22 |
| Collections | 1.02 | 1.05 |
| Other: last-tier code not yet at its steady speed, what the sampler doesn't see | 1.16 | 0.96 |
| **All** | **2.60** | **1.57** |

On the JVM, 1.39 of the 2.60 is interpreted code run while HotSpot still ran `continueAt` in its
interpreter or C1's code (the same time as the interpreted rows above, by another cut).

The JIT's first iteration over the native launcher's, 1.40, by where their times differ:
interpreted code run on the host's cold `continueAt` 1.27, other interpreted code 1.10,
first-tier code 1.00, last-tier code 0.98, collections 0.92 (the native launcher's are longer),
the rest 1.12.

Natively, the first iteration with the process's start-up and exit is 1.089 times the first
iteration (3 rounds of all 57; a hello-world program takes 11.0 ms): the launcher's start-up
(11 ms) 1.056, the program's own start before the harness's timer 1.013, the exit 1.017, the gaps
between iterations 1.001.

### By program
JIT, in the first iteration: seconds, then shares of its time (%), and `continueAt`'s libgraal compilations and traps in it:

| Program | First / steady (s) | T0 / T1 / T2 (%) | T0: loop / queued / threshold / cold / invalidated (%) | `continueAt`: interpreter / C1 / libgraal (%) | `continueAt` compiled: n, ms; first at (ms) | Traps |
|---|--:|--:|--:|--:|--:|--:|
| `deriv` | 0.570 / 0.191 | 27 / 24 / 45 | 0 / 9 / 4 / 13 / 0 | 1 / 14 / 41 | 2, 162; 164 | 2 |
| `destruc` | 0.346 / 0.179 | 24 / 8 / 62 | 0 / 15 / 7 / 2 / 0 | 1 / 13 / 44 | 3, 286; 40 | 2 |
| `puzzle` | 0.367 / 0.166 | 39 / 5 / 51 | 1 / 20 / 9 / 2 / 7 | 0 / 42 / 16 | 2, 242; 33 | 3 |
| `triangl` | 0.343 / 0.070 | 54 / 7 / 34 | 3 / 17 / 4 / 3 / 27 | 4 / 33 / 26 | 2, 278; 189 | 0 |
| `fibc` | 0.239 / 0.075 | 26 / 20 / 45 | 0 / 15 / 8 / 3 / 0 | 0 / 30 / 18 | 1, 119; 139 | 1 |
| `fibfp` | 0.208 / 0.072 | 31 / 36 / 28 | 0 / 21 / 7 / 3 / 0 | 0 / 33 / 23 | 1, 108; 121 | 0 |
| `sum` | 0.207 / 0.061 | 56 / 9 / 31 | 18 / 23 / 5 / 9 / 0 | 15 / 40 / 6 | 2, 183; 41 | 1 |
| `sumfp` | 0.201 / 0.038 | 76 / 17 / 10 | 55 / 17 / 0 / 4 / 0 | 0 / 35 / 26 | 2, 159; 34 | 2 |
| `fft` | 0.461 / 0.020 | 86 / 13 / 1 | 58 / 25 / 0 / 3 / 0 | 24 / 8 / 29 | 3, 280; 40 | 2 |
| `mbrot` | 0.204 / 0.051 | 51 / 23 / 16 | 2 / 35 / 9 / 4 / 0 | 3 / 21 / 35 | 1, 24; 36 | 1 |
| `nucleic` | 0.803 / 0.114 | 34 / 24 / 43 | 2 / 13 / 17 / 2 / 1 | 1 / 2 / 53 | 4, 612; 33 | 3 |
| `pi` | 0.115 / 0.036 | 83 / 16 / 0 | 0 / 12 / 23 / 48 / 0 | 1 / 51 / 0 | 0, 0; 187 | 0 |
| `pnpoly` | 0.288 / 0.075 | 34 / 19 / 42 | 0 / 21 / 9 / 3 / 0 | 2 / 8 / 46 | 2, 223; 48 | 2 |
| `ray` | 0.456 / 0.059 | 42 / 14 / 41 | 1 / 6 / 10 / 3 / 22 | 3 / 23 / 32 | 3, 404; 203 | 2 |
| `simplex` | 0.423 / 0.090 | 29 / 22 / 42 | 0 / 14 / 10 / 4 / 0 | 0 / 37 / 20 | 2, 279; 271 | 2 |
| `array1` | 0.492 / 0.150 | 59 / 7 / 32 | 49 / 9 / 0 / 2 / 0 | 2 / 17 / 39 | 4, 301; 42 | 3 |
| `string` | 0.067 / 0.020 | 91 / 0 / 0 | 0 / 0 / 0 / 91 / 0 | 2 / 41 / 0 | 0, 0; 41 | 0 |
| `sum1` | 0.265 / 0.028 | 92 / 0 / 0 | 75 / 15 / 0 / 3 / 0 | 3 / 8 / 38 | 2, 123; 48 | 1 |
| `cat` | 0.619 / 0.262 | 48 / 15 / 35 | 45 / 0 / 0 / 3 / 0 | 12 / 5 / 39 | 4, 264; 136 | 3 |
| `tail` | 0.305 / 0.055 | 66 / 10 / 16 | 40 / 12 / 1 / 13 / 0 | 2 / 6 / 43 | 4, 241; 40 | 2 |
| `wc` | 0.599 / 0.115 | 67 / 13 / 17 | 62 / 4 / 0 / 2 / 0 | 12 / 4 / 46 | 4, 276; 135 | 6 |
| `read1` | 0.250 / 0.071 | 57 / 38 / 0 | 0 / 13 / 25 / 19 / 0 | 1 / 12 / 38 | 2, 156; 45 | 1 |
| `compiler` | 1.469 / 0.557 | 50 / 40 / 8 | 0 / 17 / 16 / 18 / 0 | 0 / 3 / 55 | 3, 638; -3 | 2 |
| `conform` | 0.787 / 0.278 | 21 / 15 / 63 | 0 / 7 / 9 / 1 / 4 | 0 / 26 / 34 | 4, 476; 172 | 4 |
| `dynamic` | 1.076 / 0.264 | 45 / 28 / 25 | 1 / 18 / 16 / 3 / 7 | 9 / 8 / 43 | 4, 666; 223 | 5 |
| `matrix` | 0.575 / 0.187 | 42 / 15 / 41 | 1 / 23 / 12 / 4 / 2 | 0 / 16 / 39 | 2, 411; 186 | 2 |
| `maze` | 0.428 / 0.082 | 39 / 27 / 34 | 0 / 15 / 14 / 9 / 0 | 0 / 28 / 28 | 2, 225; 203 | 5 |
| `mazefun` | 0.438 / 0.195 | 29 / 14 / 55 | 0 / 16 / 10 / 2 / 0 | 1 / 45 / 11 | 2, 309; 175 | 2 |
| `paraffins` | 0.426 / 0.224 | 4 / 4 / 37 | 0 / 2 / 0 / 1 / 1 | 1 / 29 / 7 | 1, 317; 160 | 1 |
| `parsing` | 0.844 / 0.284 | 27 / 16 / 57 | 0 / 9 / 3 / 12 / 3 | 1 / 9 / 51 | 3, 377; 171 | 3 |
| `peval` | 0.903 / 0.349 | 36 / 35 / 29 | 0 / 18 / 7 / 10 / 0 | 0 / 27 / 33 | 2, 415; 214 | 2 |
| `primes` | 0.252 / 0.078 | 27 / 17 / 44 | 0 / 17 / 8 / 2 / 0 | 1 / 55 / 0 | 1, 101; 122 | 1 |
| `quicksort` | 0.330 / 0.100 | 37 / 12 / 51 | 1 / 11 / 19 / 4 / 2 | 4 / 14 / 42 | 3, 376; 68 | 4 |
| `scheme` | 0.912 / 0.427 | 33 / 28 / 36 | 3 / 17 / 6 / 8 / 0 | 0 / 11 / 48 | 4, 375; 16 | 4 |
| `slatex` | 1.792 / 0.764 | 55 / 42 / 2 | 3 / 21 / 10 / 1 / 20 | 1 / 6 / 26 | 4, 699; 217 | 4 |
| `chudnovsky` | 0.173 / 0.030 | 79 / 14 / 0 | 0 / 51 / 23 / 5 / 0 | 0 / 53 / 0 | 0, 0; 179 | 0 |
| `bv2string` | 0.206 / 0.044 | 50 / 27 / 15 | 1 / 24 / 20 / 4 / 0 | 1 / 24 / 25 | 2, 150; 49 | 1 |

Truffle's compilations from the start to the end of the first iteration, JIT / native; the queue's wait, from queued to started; the collections' pauses in the first iteration and the steady state (JIT, native):

| Program | Queued | Done T1 + T2 | Retried (hold) | Invalidated + deopts | Queue peak | Wait median (ms) | GC first / steady (ms) |
|---|--:|--:|--:|--:|--:|--:|--:|
| `deriv` | 28 / 28 | 25 / 22 | 0 / 0 | 0 / 0 | 7 / 7 | 1 / 8 | 23 / 15, 10 / 2 |
| `destruc` | 23 / 23 | 22 / 22 | 0 / 0 | 0 / 0 | 1 / 2 | 0 / 0 | 8 / 0, 3 / 1 |
| `puzzle` | 35 / 35 | 30 / 30 | 0 / 0 | 11 / 2 | 1 / 5 | 0 / 0 | 0 / 0, 2 / 0 |
| `triangl` | 5 / 8 | 3 / 6 | 0 / 0 | 1 / 26 | 1 / 1 | 0 / 0 | 8 / 0, 1 / 0 |
| `fibc` | 14 / 14 | 12 / 12 | 0 / 0 | 0 / 0 | 3 / 2 | 0 / 0 | 8 / 4, 3 / 0 |
| `fibfp` | 2 / 2 | 2 / 2 | 0 / 0 | 0 / 0 | 0 / 0 | 3 / 0 | 12 / 4, 0 / 0 |
| `sum` | 17 / 18 | 11 / 14 | 0 / 0 | 0 / 0 | 3 / 3 | 0 / 0 | 0 / 0, 0 / 0 |
| `sumfp` | 4 / 4 | 4 / 4 | 0 / 0 | 2 / 3 | 1 / 0 | 1 / 0 | 0 / 0, 0 / 0 |
| `fft` | 5 / 6 | 4 / 6 | 0 / 0 | 0 / 0 | 1 / 0 | 1 / 0 | 0 / 0, 0 / 0 |
| `mbrot` | 6 / 6 | 4 / 5 | 0 / 0 | 0 / 0 | 1 / 0 | 0 / 0 | 0 / 0, 0 / 0 |
| `nucleic` | 232 / 210 | 94 / 87 | 23 / 5 | 41 / 29 | 93 / 97 | 3 / 94 | 30 / 14, 27 / 5 |
| `pi` | 9 / 9 | 6 / 5 | 0 / 0 | 0 / 0 | 3 / 3 | 0 / 0 | 0 / 0, 0 / 0 |
| `pnpoly` | 19 / 20 | 17 / 17 | 0 / 0 | 0 / 0 | 2 / 4 | 0 / 0 | 7 / 5, 3 / 1 |
| `ray` | 58 / 58 | 46 / 41 | 0 / 0 | 5 / 4 | 8 / 13 | 1 / 4 | 8 / 0, 8 / 1 |
| `simplex` | 65 / 62 | 57 / 51 | 0 / 0 | 0 / 0 | 7 / 23 | 4 / 52 | 8 / 0, 8 / 1 |
| `array1` | 7 / 6 | 7 / 6 | 0 / 0 | 3 / 4 | 1 / 0 | 0 / 0 | 35 / 5, 146 / 46 |
| `string` | 2 / 2 | 0 / 2 | 0 / 0 | 0 / 0 | 0 / 0 | 1 / 0 | 0 / 5, 3 / 1 |
| `sum1` | 7 / 7 | 5 / 5 | 0 / 0 | 0 / 0 | 1 / 1 | 0 / 0 | 0 / 0, 0 / 0 |
| `cat` | 12 / 12 | 12 / 12 | 0 / 0 | 8 / 8 | 1 / 1 | 0 / 0 | 8 / 5, 6 / 3 |
| `tail` | 20 / 19 | 18 / 19 | 0 / 0 | 2 / 1 | 1 / 2 | 0 / 0 | 0 / 0, 5 / 3 |
| `wc` | 12 / 10 | 12 / 10 | 0 / 0 | 8 / 11 | 1 / 1 | 0 / 0 | 7 / 0, 2 / 0 |
| `read1` | 7 / 7 | 6 / 6 | 0 / 0 | 0 / 0 | 1 / 1 | 0 / 0 | 0 / 0, 0 / 1 |
| `compiler` | 1154 / 1114 | 446 / 400 | 25 / 23 | 13 / 3 | 638 / 656 | 238 / 674 | 57 / 32, 123 / 28 |
| `conform` | 174 / 178 | 113 / 92 | 6 / 6 | 1 / 0 | 42 / 69 | 29 / 88 | 16 / 6, 15 / 6 |
| `dynamic` | 460 / 332 | 169 / 99 | 51 / 20 | 170 / 7 | 147 / 176 | 21 / 159 | 26 / 13, 121 / 41 |
| `matrix` | 166 / 159 | 107 / 83 | 0 / 0 | 3 / 0 | 47 / 63 | 37 / 96 | 21 / 18, 17 / 5 |
| `maze` | 134 / 134 | 86 / 78 | 0 / 0 | 0 / 0 | 40 / 56 | 20 / 71 | 9 / 6, 7 / 2 |
| `mazefun` | 83 / 88 | 77 / 58 | 0 / 0 | 0 / 0 | 21 / 34 | 25 / 85 | 14 / 5, 10 / 3 |
| `paraffins` | 11 / 12 | 10 / 11 | 0 / 0 | 4 / 6 | 1 / 1 | 0 / 0 | 158 / 106, 1610 / 1055 |
| `parsing` | 82 / 74 | 54 / 36 | 0 / 0 | 11 / 9 | 20 / 26 | 6 / 42 | 15 / 6, 15 / 8 |
| `peval` | 202 / 189 | 66 / 62 | 15 / 15 | 6 / 0 | 84 / 89 | 54 / 101 | 29 / 13, 24 / 8 |
| `primes` | 15 / 16 | 14 / 14 | 0 / 0 | 0 / 0 | 2 / 3 | 0 / 0 | 7 / 4, 3 / 1 |
| `quicksort` | 22 / 21 | 20 / 18 | 0 / 0 | 2 / 4 | 1 / 3 | 0 / 0 | 13 / 0, 7 / 0 |
| `scheme` | 293 / 299 | 83 / 82 | 24 / 24 | 0 / 0 | 120 / 138 | 70 / 111 | 23 / 7, 27 / 12 |
| `slatex` | 173 / 166 | 135 / 79 | 4 / 4 | 9 / 0 | 31 / 96 | 102 / 569 | 12 / 9, 26 / 8 |
| `chudnovsky` | 16 / 15 | 15 / 12 | 0 / 0 | 0 / 0 | 3 / 6 | 0 / 0 | 0 / 0, 0 / 0 |
| `bv2string` | 14 / 14 | 11 / 11 | 0 / 0 | 0 / 0 | 1 / 1 | 0 / 0 | 0 / 0, 1 / 0 |

Natively: seconds, shares of the first iteration (%), and the start-up and exit:

| Program | First / steady (s) | T0 / T1 / T2 (%) | T0: loop / queued / threshold / cold / invalidated (%) | Start-up / exit (ms) |
|---|--:|--:|--:|--:|
| `deriv` | 0.487 / 0.234 | 5 / 50 / 45 | 0 / 5 / 0 / 0 / 0 | 11 / 4 |
| `destruc` | 0.235 / 0.201 | 9 / 6 / 86 | 1 / 6 / 2 / 0 / 0 | 12 / 2 |
| `puzzle` | 0.213 / 0.148 | 9 / 16 / 76 | 0 / 7 / 1 / 0 / 1 | 12 / 3 |
| `triangl` | 0.180 / 0.072 | 18 / 50 / 32 | 4 / 8 / 0 / 0 / 6 | 12 / 2 |
| `fibc` | 0.135 / 0.070 | 7 / 37 / 54 | 0 / 7 / 1 / 0 / 0 | 11 / 3 |
| `fibfp` | 0.051 / 0.030 | 16 / 33 / 49 | 0 / 16 / 0 / 0 / 0 | 11 / 1 |
| `sum` | 0.078 / 0.061 | 11 / 20 / 69 | 2 / 8 / 0 / 0 / 0 | 11 / 2 |
| `sumfp` | 0.075 / 0.035 | 46 / 13 / 41 | 41 / 5 / 0 / 0 / 0 | 11 / 2 |
| `fft` | 0.066 / 0.017 | 56 / 33 / 12 | 24 / 28 / 0 / 4 / 0 | 11 / 2 |
| `mbrot` | 0.074 / 0.049 | 22 / 29 / 46 | 0 / 19 / 1 / 1 / 0 | 11 / 2 |
| `nucleic` | 0.589 / 0.159 | 9 / 36 / 54 | 0 / 4 / 2 / 3 / 0 | 20 / 5 |
| `pi` | 0.028 / 0.024 | 38 / 62 / 0 | 3 / 15 / 12 / 8 / 0 | 12 / 2 |
| `pnpoly` | 0.143 / 0.089 | 13 / 45 / 42 | 1 / 12 / 0 / 0 / 0 | 12 / 3 |
| `ray` | 0.228 / 0.060 | 6 / 24 / 68 | 0 / 4 / 1 / 1 / 0 | 12 / 9 |
| `simplex` | 0.294 / 0.117 | 13 / 34 / 53 | 0 / 11 / 1 / 2 / 0 | 14 / 15 |
| `array1` | 0.315 / 0.241 | 18 / 5 / 76 | 11 / 6 / 0 / 0 / 0 | 12 / 2 |
| `string` | 0.032 / 0.027 | 89 / 9 / 0 | 3 / 60 / 25 / 0 / 0 | 11 / 2 |
| `sum1` | 0.096 / 0.070 | 100 / 0 / 0 | 92 / 8 / 0 / 0 / 0 | 11 / 2 |
| `cat` | 0.607 / 0.477 | 19 / 18 / 63 | 18 / 0 / 0 / 1 / 0 | 11 / 2 |
| `tail` | 0.169 / 0.137 | 38 / 12 / 51 | 7 / 9 / 1 / 21 / 0 | 11 / 2 |
| `wc` | 0.306 / 0.140 | 39 / 19 / 42 | 36 / 2 / 0 / 0 / 0 | 11 / 2 |
| `read1` | 0.127 / 0.124 | 38 / 61 / 0 | 1 / 5 / 27 / 5 / 0 | 11 / 2 |
| `compiler` | 1.462 / 0.642 | 45 / 49 / 6 | 0 / 27 / 3 / 15 / 0 | 118 / 5 |
| `conform` | 0.665 / 0.330 | 7 / 27 / 65 | 0 / 5 / 1 / 2 / 0 | 14 / 25 |
| `dynamic` | 0.993 / 0.367 | 37 / 44 / 19 | 2 / 23 / 3 / 7 / 2 | 21 / 5 |
| `matrix` | 0.508 / 0.258 | 18 / 35 / 47 | 0 / 15 / 1 / 2 / 0 | 14 / 26 |
| `maze` | 0.264 / 0.116 | 17 / 46 / 38 | 1 / 12 / 2 / 2 / 0 | 15 / 25 |
| `mazefun` | 0.355 / 0.215 | 13 / 21 / 66 | 0 / 11 / 1 / 1 / 0 | 12 / 3 |
| `paraffins` | 2.182 / 0.934 | 1 / 2 / 26 | 0 / 0 / 0 / 0 / 1 | 12 / 9 |
| `parsing` | 0.672 / 0.370 | 9 / 24 / 67 | 0 / 4 / 1 / 2 / 2 | 18 / 19 |
| `peval` | 0.797 / 0.414 | 27 / 49 / 24 | 0 / 17 / 1 / 8 / 0 | 15 / 5 |
| `primes` | 0.110 / 0.072 | 11 / 14 / 68 | 0 / 10 / 1 / 0 / 0 | 12 / 3 |
| `quicksort` | 0.217 / 0.101 | 18 / 13 / 70 | 0 / 4 / 14 / 0 / 0 | 19 / 3 |
| `scheme` | 1.140 / 0.562 | 17 / 41 / 42 | 1 / 10 / 1 / 5 / 0 | 17 / 38 |
| `slatex` | 1.254 / 0.763 | 73 / 26 / 0 | 0 / 44 / 3 / 26 / 0 | 23 / 6 |
| `chudnovsky` | 0.041 / 0.021 | 98 / 0 / 0 | 0 / 2 / 7 / 89 / 0 | 12 / 2 |
| `bv2string` | 0.098 / 0.048 | 16 / 41 / 40 | 0 / 14 / 2 / 0 / 0 | 12 / 2 |

### What the hypotheses came to

- *(a) The host's warm-up, on the JVM.* Holds, and is the largest single part of the gap to the
  native launcher: interpreted code run while HotSpot still ran `continueAt` in its interpreter or
  as C1's code is 1.27 of the JIT's 1.40 over the native launcher. It is the most in programs that
  are mostly interpreted and short: `primes` 56% of the first iteration, `chudnovsky` 53%, `pi`
  52%, `mazefun` 46%, `string` 43%, `puzzle` 42%. libgraal's first compilation of `continueAt`
  is installed 16-271 ms into the first iteration (`compiler`'s 3 ms before it begins, `pi`'s and
  `chudnovsky`'s only after it ends), and 1-4 of its compilations end within the iteration
  (24-700 ms of compiler threads' time in all), after traps at instructions its profile hadn't
  seen (`null_assert_or_unreached0`, `reinterpret`), as M10-02 found.
- *(b) Loops in a procedure entered once.* Holds, for the loop programs: 40-75% of the first
  iteration interpreted in such a loop on the JVM (`sum1` 75, `wc` 62, `fft` 58, `sumfp` 55,
  `array1` 49, `cat` 45, `tail` 40), and natively `sum1` 92, `sumfp` 41, `wc` 36, `fft` 24. Not
  `ray` and `triangl`: their interpreted time is after invalidations (22-27%) and in the queue.
  The loop's iterations count towards its procedure's compilation, but the procedure is compiled
  only at its next call, and the running loop leaves the interpreter only by on-stack replacement,
  after 100,352 back edges.
- *(c) Programs of many procedures waiting for their compilations.* Holds, and it is the queue:
  `compiler` queues 1,154 compilations before its first iteration ends, finishes 446, and has up
  to 638 waiting (656 natively), with a median wait of 238 ms on the JVM and 674 ms natively;
  `scheme`, `peval`, `dynamic`, `nucleic`, `slatex`, `matrix`, `maze`, `conform` and `mazefun`
  have queues of 21-176 and median waits of 3-102 ms on the JVM and 71-569 ms natively. More than
  half of `compiler`'s queued compilations (626-631 of about 1,150) are never started: the
  engine's close unqueues them at the exit. M12-05 found that 8 compiler
  threads instead of 6 didn't shorten these programs; the queue's size says fewer or smaller
  compilations, not more threads (each thread compiled at about 16 ms a compilation).
- *(d) The compile hold's retries.* Not a first-iteration cost: at most 60 retries before the
  first iteration ends (`dynamic`; 15-25 in `compiler`, `scheme`, `peval`, `nucleic`), each
  declined within a few ms, 28 ms of compiler threads' time at most. M17-03 measures them on
  deep recursions.
- *(e) The native launcher's exit.* Doesn't hold: an exit takes 2 ms (median; 0.6 ms for a
  hello-world program), at most 38 ms (`scheme`, 6-38 ms between runs, with no compilation
  logged after its last line). "With startup"'s outliers are the programs' own start: `mperm`
  builds its permutation lists before the harness's timer starts (0.68-0.86 s, of which 0.56-0.69 s
  is 4 collections, one of them full), and `compiler` reads and expands its 11,198 lines (0.12 s). M13's 0.74 s for
  `mperm` and 0.20 s for `compiler` were these.

Two more causes, not hypotheses: first-tier code (1.19 on the JVM, 1.22 natively, the largest
native one: `compiler`, `peval`, `dynamic`, `maze`, `deriv` and `pi` spend 44-62% of their first
iteration in it natively), and invalidations (`triangl` 27%, `ray` 22%, `slatex` 20% on the JVM).

### M17-02's candidates, ranked

What each would give the first iteration's geometric mean ×fastest (M14's report: JIT 4.01,
native 2.90), from the split above: all of its added time removed, an upper bound, and half of
it. On-stack replacement and the queue are both launchers'.

| Candidate | JIT: all | JIT: half | Native: all | Native: half |
|---|--:|--:|--:|--:|
| The host's warm-up (interpreted code on cold `continueAt`) | 0.82 (3.27) | 0.91 (3.66) | – | – |
| Fewer or smaller compilations before compiled code runs (the queue) | 0.88 (3.52) | 0.94 (3.77) | 0.92 (2.68) | 0.96 (2.79) |
| First-tier code sooner at the last tier | 0.89 (3.56) | 0.95 (3.79) | 0.86 (2.50) | 0.93 (2.69) |
| On-stack replacement sooner (or a loop's procedure queued without waiting for a call) | 0.90 (3.60) | 0.96 (3.84) | 0.96 (2.79) | 0.98 (2.84) |
| Lower first-tier thresholds (below the threshold, never compiled) | 0.87 (3.47) | 0.94 (3.76) | 0.96 (2.77) | 0.97 (2.82) |
| Fewer invalidations | 0.98 | 0.99 | 1.00 | 1.00 |
| The native launcher's exit | – | – | 0.98 (with start-up) | – |

The threshold row is the least likely to move: M8-03 measured lower thresholds (small gains, and
experimental options), and most code below them is run a few times only. Half of the host's
warm-up, the queue and on-stack replacement together would take the JIT's first iteration to 0.86
(3.44), within plan.md's target of 3.5, which stays; half of the queue, first-tier code and
on-stack replacement natively to 0.87 (2.53), within its 2.55.

M17-02 measured them. One is kept, against this ranking: a first-tier threshold of 100 on the JVM
launcher, which makes these programs' first iterations 0.96 times as long (design.md D17, "The
first tier's threshold"). No wider warm-up of the host, smaller first-tier code, fewer first-tier
compilations, earlier last tier or earlier on-stack replacement made the geometric mean shorter by
more than an A/A pair differs, on either launcher; D17, "Shorter first iterations: what else M17-02
measured", has each one's numbers.

### M14's first-iteration follow-ups (#418)

M14's exit had `paraffins`' native first iteration at 1.67 times M13's report and `nucleic`'s at
1.10 (JIT) and 1.12 (native), against M13's single run. Interleaved here: M13's last code
(`9bb7276`, #347) against `main` (`d53c575`) with an A/A pair, 8 rounds, 3 iterations at the
report's counts, a 1-minute load of 2.0-5.6, the medians of each round's ratio to M13's:
`nucleic`'s first iteration 0.95 and 1.00 (A/A) on the JVM, 1.02 and 1.02 natively;
`paraffins`' native first iteration 1.00 and 1.07 (its steady state 0.98 and 0.83). Neither is
slower. `paraffins`' native first iteration is 80-90% collections, with one full collection or
two (1.2-1.4 s for two), so it takes about 1.4 s or about 2 s: M13's build 1.33-1.45 s in 3 of
its 8 runs and 1.91-2.19 s in 5, `main` 1.91-2.21 s in its 16 here and 1.39 s in one of the
traced runs above. M13's report met the short one. Where its full collections fall is the
collector's (M17-08, which lists `paraffins`). The steady-state follow-ups, `slatex` and `bv2string` on the JVM, are
M17-04's.

## Polyglot

`polyglot/foreign.scm` (ours) times foreign access, `(graalvm polyglot)`
(design.md D20): Scheme calling a function of GraalVM's SimpleLanguage (SL)
in a loop, at a call site (`calls`) and as a tail call that a trampoline
makes (`tail-calls`); reading a Java `int[]`'s elements (`elements`) and a
Java object's field (`members`) with `foreign-ref`; and SL calling a Scheme
procedure back (`callbacks`, in SL loops of 1,000). SL is a test-only
dependency (design.md D20), so the program runs on a module path of its own,
`//bench/polyglot:jars` (the launcher's modules and SL), not through
`benchmark`:

```
bazel build //bench/polyglot:jars //bazel:jdk
bazel-bin/bazel/jdk/bin/java -XX:+UseSerialGC -Xmx2g \
  --enable-native-access=org.graalvm.truffle,org.graalvm.shadowed.jline --sun-misc-unsafe-memory-access=allow \
  -p bazel-bin/bench/polyglot/jars --add-modules ALL-MODULE-PATH -m scheme.launcher/scheme.launcher.SchemeMain \
  bench/polyglot/foreign.scm 30 1000000        # ITERATIONS COUNT [CASE ...]
```

It prints a line per case and iteration, `<case> <iteration> <milliseconds>`,
and checks each case's result. For the interpreter, add
`-Dpolyglot.engine.AllowExperimentalOptions=true -Dpolyglot.engine.Compilation=false`
(and a smaller count). design.md D20 ("Foreign access in compiled code") has
the A/B numbers. Neither `bench-check` nor the report runs it.

## Failures

Programs that don't run or don't pass their own check. A row is either out of
scope, or can't run yet and is to be fixed by a conformance PR (plan.md
M5-01). `benchmark` still runs them: a listed program that fails is logged
and gives no times, and one that passes fails the run until its row is
removed. Each row: the set, the program, why.

Every R7RS-small program of both sets runs and passes its check; the rows
below are Larceny's 16 Red Edition programs, out of scope.

| Set | Program | Reason |
|---|---|---|
| `larceny` | `dderiv` | out of scope: R7RS-large (Red Edition): imports `(scheme hash-table)`, `(scheme comparator)` |
| `larceny` | `bibfreq` | out of scope: R7RS-large (Red Edition): imports `(scheme list)`, `(scheme sort)`, `(scheme hash-table)`, `(scheme comparator)` |
| `larceny` | `bibfreq2` | out of scope: R7RS-large (Red Edition): imports `(scheme list)`, `(scheme sort)`, `(scheme hash-table)`, `(scheme comparator)` |
| `larceny` | `hashtable0` | out of scope: R7RS-large (Red Edition): imports `(scheme hash-table)`, `(scheme comparator)` |
| `larceny` | `listsort` | out of scope: R7RS-large (Red Edition): imports `(scheme sort)` |
| `larceny` | `vecsort` | out of scope: R7RS-large (Red Edition): imports `(scheme sort)` |
| `larceny` | `list` | out of scope: R7RS-large (Red Edition): imports `(scheme list)` |
| `larceny` | `ilist` | out of scope: R7RS-large (Red Edition): imports `(scheme ilist)` |
| `larceny` | `rlist` | out of scope: R7RS-large (Red Edition): imports `(scheme rlist)` |
| `larceny` | `vector` | out of scope: R7RS-large (Red Edition): imports `(scheme vector)` |
| `larceny` | `set` | out of scope: R7RS-large (Red Edition): imports `(scheme set)`, `(scheme list)`, `(scheme sort)`, `(scheme comparator)` |
| `larceny` | `charset` | out of scope: R7RS-large (Red Edition): imports `(scheme charset)`, `(scheme sort)` |
| `larceny` | `stream` | out of scope: R7RS-large (Red Edition): imports `(scheme stream)` |
| `larceny` | `lseq` | out of scope: R7RS-large (Red Edition): imports `(scheme generator)`, `(scheme lseq)` |
| `larceny` | `generator` | out of scope: R7RS-large (Red Edition): imports `(scheme generator)` |
| `larceny` | `text` | out of scope: R7RS-large (Red Edition): imports `(scheme text)` |
