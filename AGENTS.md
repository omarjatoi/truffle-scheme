# AGENTS.md

R7RS-small Scheme on GraalVM Truffle (Bytecode DSL). Goal: full R7RS-small
conformance, including re-entrant multi-shot continuations and proper tail
calls, with JIT performance.

## Direction

What the repository has decided, and where:

- **R7RS is the target**, with its errata (r7rs.org). The vendored suites
  are how we check it, not what defines it: where a suite expects a result
  R7RS calls "an error", R7RS wins and the test is a listed exception
  (`tests/r7rs-larceny/README.md`), and chibi-scheme's own behaviour is a
  reference for `tests/diff`, not the spec (design.md D8, D9, D18).
- **GraalVM's and Truffle's own mechanisms over custom ones**, wherever
  they fit, conformance first (design.md's preamble, D13, D17;
  docs/truffle-guidance.md checks the runtime against GraalVM's guidance).
- **Usability: an option takes effect or fails with a clear error**, never
  silently ignored (plan.md M10-04, the maintainer's rule).
- **Remote-first Bazel.** Linux actions and tests run on BuildBuddy's
  executors; macOS's C and C++ run on this Mac until remote Macs exist
  (design.md D11).
- **CI runs what runs on every commit**; benchmarks, the threshold check
  and the native image are local (design.md D11, the maintainer's choice).
- **The JIT and the native image come first for performance**: they are how
  most people run the implementation. The interpreter must not be slow or
  badly designed, but a trade that makes the JIT or the native image faster
  at the interpreter's expense is acceptable (design.md's preamble, the
  maintainer's priority).
- **Performance claims are measured**: interleaved A/B runs on one machine,
  stating its load, and leaving out runs whose 1-minute load was above 10
  (bench/README.md "Thresholds"; plan.md M8-M10).

## Read first

- `docs/design.md`: architecture and the **Decisions** section. Don't
  re-propose an option listed there as rejected without new evidence. If you
  think a decision is wrong, change it in `docs/design.md` in a PR of its
  own that says why, before (not in) the task that depends on it.
- `docs/plan.md`: current milestone, task checklist, and the generated status
  block. Your task is one checklist item there.

## When the user says "start"

Take the next task all the way to a merged PR, then carry on with the next
one. There are no human gates: don't wait for approval, and merge your own
PR once it's green. Several agents may work at once, each on its own task
in its own worktree (as in M4, and M10's *(early)* tasks): another agent's
open PR is theirs to finish, and a task an open PR already covers isn't
yours to take.

1. **Sync.** `git fetch origin && git switch main && git pull --ff-only`.
   If one of your PRs is still open (`gh pr list`), finish it first:
   address its review, fix red checks, or merge it if it's green.
2. **Choose** the first unchecked task in the current milestone (the first
   one in `docs/plan.md` with unchecked tasks) whose dependencies are
   checked. If none qualifies, take the next milestone's *(early)* tasks.
   If the milestone's exit criteria are met, draft the next milestone's
   tasks in the same format, as a PR titled `Plan: Draft the M<n> tasks`.
   Say in one line what you picked.
3. **Work** on a branch `<id>-<short-name>`, following "Working style".
   If the task needs a decision design.md doesn't record, or changes one,
   that goes first, in a PR of its own ("Read first"; M10-01 did: #210 and
   #214, then #211). Tick the task's checkbox in `docs/plan.md` (outside
   the status block). Run `bazel test //...` before opening the PR
   (AGENTS.md "Commands").
4. **Open the PR** (not a draft), titled `<ID>: <what the change does>`,
   for example `M2-05: Spill deep non-tail recursion to the heap at a depth
   threshold`. The title becomes the squash commit on `main`
   (`<title> (#n)`, empty body), so it describes the change rather than
   repeating the task name.
5. **Merge** once the Buildkite build, `buildkite/truffle-scheme`, is
   green (`gh pr checks <n> --watch`):
   `gh pr merge <n> --squash --delete-branch`. If a check fails, fix it on
   the branch. Never merge red. `main`'s ruleset requires the branch to be
   up to date: if the PR is behind, `gh pr update-branch <n> --rebase`, and
   wait for the new build.
6. **Finish** with the PR link and one line of evidence for each "Done
   when" item, then go back to step 1.

## Reviewing

Only when asked. You didn't write the code you're reviewing. Check the PR against the rules in
this file, the decisions in `docs/design.md`, and the task's "Done when"
items in `docs/plan.md`. Post one PR comment that starts with `Agent review`,
listing violations and claims without evidence, most serious first. Don't
push fixes.

## Environment

Run everything inside `nix develop`. It provides `bazel` (bazelisk, at
`.bazelversion`), Python, git, `gh`, chibi-scheme and a GraalVM CE 25.6 JDK
(`JAVA_HOME`). Bazel downloads its own copy of that GraalVM release
(`bazel/graalvm.bzl`): it compiles and runs everything, and its Graal
compiler is the JIT the tests use. It also builds the chibi-scheme the
differential tests compare against, from the same release's source
(`bazel/chibi.bzl`). Truffle comes
from Maven Central at exactly the GraalVM version (`TRUFFLE_VERSION` in
`MODULE.bazel`); the build fails if the two differ (design.md D11).

Bazel executes remotely by default, on BuildBuddy's Linux executors with
their shared cache (`--config=remote` in `.bazelrc`): builds still produce
this machine's binaries, and tests run on the executors. C and C++ for a
macOS target (the native launcher, chibi-scheme) build on this Mac with
Xcode's toolchain, through the platforms in `bazel/platforms` (design.md
D11, "Platforms and C and C++ toolchains"). It needs a
BuildBuddy API key in `~/.bazelrc`:
`common:buildbuddy --remote_header=x-buildbuddy-api-key=<key>`. Offline,
`--config=local` runs everything here.

## Commands

Bazel builds and tests everything (`MODULE.bazel`, design.md D11). Every
build step and test is cached on its inputs, so a run redoes only what a
change affects. The repository's other commands are `bazel run //:r7rs --
<command>` (`tests/harness/main.py`).

```
bazel test //...                          # all checks and tests: run this before opening a PR
bazel test --test_tag_filters=lint //...  # just the static checks (CI: checks)
bazel build //...                         # build everything (javac, warnings are errors)
bazel test //tests:unit_jit               # JUnit in tests/scheme/test, Graal JIT in the background (a test per class)
bazel test //tests:unit_compile           # same, compile immediately; failures are errors
bazel test //tests:unit_torture           # same, capture + resume (from copies) at every non-tail call
bazel test //tests:unit_torture_owned     # same, but the captured frames stay owned: resumed in place
bazel test //tests:unit_jit_ReaderTest    # one class in one mode
bazel test //tests:conformance            # every suite section, interpreted, compiled and under both tortures; the status block
bazel test //tests:conformance_larceny_base   # one section (conformance_compile_..., conformance_torture_..., conformance_torture_owned_...)
bazel test //tests:srfi                   # each SRFI's tests (tests/srfi, tests/srfi-ours), interpreted, compiled and under both tortures; the runner's own tests; docs/srfi.md's block
bazel test //tests:srfi_16                # one SRFI's (srfi_compile_16, srfi_torture_16, srfi_torture_owned_16; tests/srfi-ours/README.md)
bazel test //tests:diff //tests:spec      # tests/diff vs chibi-scheme (and under both tortures); tests/spec
bazel test //tests:space //tests:tools    # tail loop and deep recursion under -Xss256k; the tools' smoke tests
bazel test //tests:memory                 # tests/memory under a 64 MB heap through the launcher: an error or the out-of-memory message, never a stack trace (design.md D8)
bazel test //src/runtime:all              # one project's static checks (format, checkstyle, ecj, spotbugs)
bazel build //:scheme                     # the launcher: bazel-bin/scheme [-I dir]... [file.scm [arg]...]
bazel-bin/scheme --dap file.scm           # with GraalVM's tools: --inspect, --dap, --cpusampler, --memtracer
bazel run //:r7rs -- test                 # both conformance suites, interpreter only, a line per section
bazel run //:r7rs -- test -v 6.10         # one section (chibi's 6.10, Larceny's base, ...), listing failing tests
bazel run //:r7rs -- test --compile       # Graal JIT, compile immediately (also --torture, --torture-owned, --suite larceny); these modes run with -ea -Dtruffle.DetailedAssertions=true, as the Bazel tests do
bazel run //:r7rs -- test --srfi 16 -v    # one SRFI's tests (or --srfi all), with the same mode options
bazel run //:r7rs -- status               # regenerate the status block in docs/plan.md and the SRFI tests' block in docs/srfi.md
bazel run //:r7rs -- conformance-report   # the conformance and SRFI tests' last results, a table per suite and one of SRFIs
bazel run //:r7rs -- diff path/to/file.scm   # run under chibi and under us; compare stdout + exit status
bazel run //:r7rs -- vendor-srfi 244 16   # re-vendor SRFIs' own tests at their pinned commits (the first time: --files; tests/srfi/README.md)
bazel run //:r7rs -- fuzz --seed 7 --count 2000   # random programs vs chibi (--mode interp,compile,torture,...; all but interp with those assertions; native: bazel-bin/scheme-native or --native FILE); minimises mismatches (tests/fuzz/README.md)
bazel test //tests/fuzz:fuzz_smoke        # a fixed seed's 300 random programs, interpreted, vs chibi
bazel test //tests/fuzz:fuzz_smoke_native # the same programs through the native launcher (manual, as the native tests are)
bazel test //tests/fuzz:fuzz_campaign     # the long campaigns, every mode, 60,000 programs each, sharded on the executors (manual; also fuzz_campaign_<mode>[_<seed>])
bazel run //:r7rs -- format               # format Java code (GraalVM's Eclipse formatter settings)
bazel test //tests:readme                 # docs/usage.md's and docs/embedding.md's commands as written, and their samples
bazel build //:scheme-native              # the native launcher, bazel-bin/scheme-native (design.md D17; a minute, ~3 GB)
bazel test //tests:readme_native //tests:conformance_native //tests:space_native //tests:memory_native //tests:launcher_vm_native //tests:launcher_native //tests:compile_bound_native //tests:srfi_native   # its docs, both conformance suites, deep recursion, running out of memory, --vm. options and scripts through it, its bound on runtime-compiled methods, the SRFIs' tests (Linux, on the executors)
bazel test --platforms=//bazel/platforms:macos_arm64 //tests:launcher_vm_native   # a native test for this Mac, run here
bazel run //:r7rs -- benchmark ecraven:fib         # one benchmark program, JIT (bench/README.md: options, failures)
bazel run //:r7rs -- benchmark larceny:* --mode=*  # every program of a set, JIT and interpreter
bazel run //:r7rs -- bench-check          # benchmark subset vs bench/thresholds.json, fails on a regression
nix develop .#bench -c bazel run //:r7rs -- bench-report   # the comparative report, docs/benchmarks.md
bazel run @jvm//:pin                      # after changing a Maven artifact in MODULE.bazel
```

A failing test's output is printed; every test's is in
`bazel-testlogs/<package>/<test>/test.log`. A new test class
(`tests/scheme/test/**/*Test.java`), `tests/diff` program, `tests/spec`
case or SRFI's tests (`tests/srfi/<N>/`, `tests/srfi-ours/<N>/`) is picked up by itself; a new source directory needs a `BUILD.bazel`
like its neighbours'.

Before opening a PR: `bazel test //...`. If
you touched `src/runtime` or any Bytecode DSL operation, also run `bazel run
//:r7rs -- test --compile`. If the change may affect performance, run
`bazel run //:r7rs -- bench-check`. A PR that changes performance on purpose
commits new thresholds and says why (bench/README.md "Thresholds"); never
raise one by hand. If it changes the native-image configuration, run `bazel
test //tests:readme_native //tests:conformance_native //tests:space_native
//tests:launcher_vm_native //tests:compile_bound_native`.

CI runs on Buildkite (`.buildkite/pipeline.yml`), for every commit, and only
what runs on every commit, one `bazel` command per step: `checks` (the lint
tests) and `tests` (every other test, the conformance tests and the docs'
commands among them). The required check is the build,
`buildkite/truffle-scheme`; which steps can fail it is set in
`.buildkite/pipeline.yml`. Its hook loads `nix develop .#ci` (just `bazel`)
and writes the agent's `~/.bazelrc` (`--config=ci`, the BuildBuddy key).
Actions and tests run on BuildBuddy's executors, like everyone's; the
`buildbuddy` annotation links the commit's invocations, where each test's
result is.
Benchmarks, the threshold check and the native image are local commands.

## Rules (each one is enforced by `bazel test //...`)

1. **Java builtins never call Scheme directly.** A builtin that must invoke a
   procedure (`apply`, `call/cc`, `eval`, `load`) returns a `TailCall`
   request instead. Anything that needs a non-tail call (`map`, `for-each`,
   `call-with-values`, `dynamic-wind`, `raise`, ...) lives in the Scheme
   prelude (design.md D5). Check: `//tests:rules`.
2. **Every non-tail call site is emitted by `CallSiteEmitter`.** Never emit a
   raw call operation. Check: torture mode.
3. **Continuation segments are immutable once shared.** A segment any
   continuation can reach is copied on every resume (`PromptDriver.resume`);
   only a segment the driver alone owns is resumed in place, once (design.md
   "Owned segments"). When in doubt, a segment is shared. Check: torture mode
   resumes every shared segment twice; owned torture keeps its captures'
   segments owned, so every non-tail call resumes in place, and fails if a
   segment resumed in place is ever resumed again.
4. **No Java recursion proportional to Scheme depth.** This includes the
   reader, printer, `equal?`, and the expander: use explicit stacks. Check:
   `tests/spec/deep-*`.
5. **Tail calls use constant space.** Check: `tests/spec/tail-*`, which run
   under a memory limit.

## Never

- Edit anything under `tests/r7rs/`, `tests/r7rs-larceny/` or `tests/srfi/`
  (except the `## Exceptions` tables in `tests/r7rs-larceny/README.md` and
  `tests/srfi/README.md`, which list tests that expect a result where R7RS,
  or the SRFI, says "it is an error", and, by the maintainer's decision on
  each, SRFI tests that the SRFI's own text contradicts (design.md D21);
  adding a row needs the text that says so; `bazel run //:r7rs -- vendor-srfi` alone writes `tests/srfi/<N>/`), change or delete an existing case in
  `tests/spec/`, or edit the status block in `docs/plan.md` by hand. `bazel run //:r7rs -- status` regenerates the block, and
  `bazel test //...` fails if it's stale, so commit the regenerated block with your change. If a test looks wrong, explain why in the
  PR and stop.
- Skip, disable, or loosen a test to make it pass. That includes listing a
  `tests/spec/` case in `SPEC_PENDING` (`tests/BUILD.bazel`) once it has
  passed: an entry goes away when the task it names lands, and never comes
  back.
- Merge a PR whose Buildkite build isn't green, or bypass branch
  protection.
- Change the GraalVM or Truffle version (`bazel/graalvm.bzl`,
  `TRUFFLE_VERSION` in `MODULE.bazel` and nixpkgs in `flake.lock` move
  together), change `.bazelversion`, add libraries (Maven artifacts in
  `MODULE.bazel`), or change `flake.nix`/`flake.lock`, unless the task says to.
- Edit the vendored benchmark sets in `bench/r7rs-ecraven/` and
  `bench/r7rs-larceny/` other than their `README.md` (`bazel run //:r7rs --
  vendor-benchmarks` re-vendors them). A program that fails goes in `bench/README.md`'s Failures
  table, with its reason.

## Truffle conventions

- Put `@TruffleBoundary` on anything that shouldn't be partially evaluated:
  Java collections, string formatting, `BigInteger` arithmetic, recursion,
  I/O.
- Express behavior as `@Specialization`s on Bytecode DSL operations.
  Hand-written nodes need a reason in the PR description.
- Before mutating node state on a rare path, call
  `CompilerDirectives.transferToInterpreterAndInvalidate()`. The DSL does
  this for specializations; you do it everywhere else.
- Global bindings use one `Assumption` per cell. Compiled code never reads
  mutable global state without one.
- Fixnum operations overflow into `SBigInteger` and never wrap. Big results
  that fit in a `long` are demoted back.
- Variables targeted by `set!` live in a `Box`, never directly in a frame
  slot (design.md D2). A shared segment's frame is copied on every resume
  (rule 3).
- All I/O goes through `TruffleLanguage.Env` (`TruffleFile`, Env streams),
  never `java.io` or `java.nio` directly; the one exception is SRFI 106's
  sockets, only when `Env.isSocketIOAllowed()` (design.md D10, D21). Text
  operations use `Locale.ROOT`.
- Primitive errors throw `SchemeError`, never a raw Java exception
  (design.md D8).
- Format Java with `bazel run //:r7rs -- format` before committing. The lint
  tests fail if the formatter would change anything, and also run Checkstyle,
  ECJ and SpotBugs.
- Only projects that need generated code set `truffle_dsl = True` in their
  `BUILD.bazel`. Keep it that way so edits elsewhere don't re-run the processor.

## Working style

- One task, one PR. Out-of-scope findings go under **Follow-ups** in the PR
  description. Don't fix them in the same PR.
- Write the failing test first, in `tests/scheme/test/`. If you think a case
  belongs in `tests/spec/`, add it in a separate PR whose only change is
  the new case, in the format `tests/spec/README.md` describes.
- If the same failure survives two different fix attempts, stop and write up
  what you tried and what you observed.
- In the PR description, include what changed, which conformance sections
  changed state, any follow-ups, and anything that surprised you.

## Areas

The areas are the ownership map for primitives and prelude code. M4 ran
one agent per area, in parallel; each area owns its files, so two areas
never edit the same file, and agents working in parallel still don't. To add a primitive, add its class and its
`PrimitiveSpec` to the area's builtins file. To add a procedure written in
Scheme, add it to the area's prelude file and its name to the area's
declarations file's `export`. Don't edit another area's files, the standard
libraries (`src/prelude/scheme/prelude/scheme.*.sld`, which already export
every R7RS name and pick up new definitions by themselves), `Builtins.java`
or `r7rs.prelude.sld`. Builtins are in `src/builtins/scheme/builtins/`;
prelude and declarations files are in `src/prelude/scheme/prelude/`.

| Area | R7RS | Builtins | Prelude | Declarations |
|---|---|---|---|---|
| Numeric tower | §6.2 | `NumberPrimitives.java` (+ `Arithmetic*.java`) | `numbers.scm` | `numbers.decls.scm` |
| Characters, strings, symbols | §6.5–6.7 | `CharStringPrimitives.java` | `chars-strings.scm` | `chars-strings.decls.scm` |
| Lists and vectors | §6.4, §6.8 | `ListVectorPrimitives.java` (+ `Lists.java`) | `lists-vectors.scm` | `lists-vectors.decls.scm` |
| Bytevectors | §6.9 | `BytevectorPrimitives.java` | `bytevectors.scm` | `bytevectors.decls.scm` |
| Control and exceptions | §6.1, §6.10, §6.11 | `ControlPrimitives.java` | `control.scm` | `control.decls.scm` |
| I/O and ports | §6.13 | `IoPrimitives.java` | `io.scm` | `io.decls.scm` |
| `eval` and environments | §6.12 | `EvalPrimitives.java` | `eval.scm` | `eval.decls.scm` |
| Process context and time | §6.14 | `ProcessTimePrimitives.java` | `process-time.scm` | `process-time.decls.scm` |

- All areas share one namespace, `(r7rs %prelude)`, so they can use each
  other's procedures inside procedure bodies. Top-level code in a prelude file
  runs when the library loads, so it may only call primitives and procedures
  of areas included before it, in `r7rs.prelude.sld`'s order (numbers,
  chars-strings, lists-vectors, bytevectors, control, io, eval,
  process-time). For example, io.scm's `current-output-port` is a
  `make-parameter` from control.
- A primitive's name must be unique across areas; the language refuses to
  start if two areas register the same one.
- An area's tests go in their own files: `tests/scheme/test/<Area>Test.java`
  and `tests/diff/<area>-*.scm`.
- Shared helpers (`TypePredicate.java`, `Lists.java`) are for using, not for
  adding area-specific code to.

The SRFIs (design.md D21) are areas too, a group each (docs/srfi.md, "Groups
and order"). A group owns, for each SRFI docs/srfi.md's survey puts in it,
its libraries in `src/srfi/scheme/srfi/` (`srfi.<N>.sld`,
`srfi.<N>.<name>.sld`) and its directory of included code (`<N>/`), its
tests (`tests/srfi/<N>/`, `tests/srfi-ours/<N>/`, `tests/diff/srfi-<N>-*.scm`,
`tests/space/srfi-<N>-*`), and for the group its builtins file in
`src/builtins/scheme/builtins/` and its unit tests,
`tests/scheme/test/Srfi<Group>Test.java`. A SRFI primitive is named
`%srfi-<N>-<name>` and renamed by its library's `export`; `Builtins`
refuses to start on any other form. The infrastructure (INF) owns the rest
of `src/srfi/` (its `BUILD.bazel`, the name table `names.scm`), the SRFI
test macros and docs/srfi.md's generated parts; files no group owns change
only in the tasks that name them (plan.md, M15's "Areas").

| Group | SRFIs | Builtins |
|---|---|---|
| INF: infrastructure | the names, the R7RS re-exports | — |
| TEST: testing | 64, 78, 269, 252 | `SrfiTestPrimitives.java` |
| LIST: lists | 1, 117, 116, 101, 132, 95, 134, 274 | `SrfiListPrimitives.java` |
| SYN: syntax libraries | 8, 2, 26, 31, 145, ... | `SrfiSynPrimitives.java` |
| HASH: comparators and tables | 128, 162, 125, 69, 126, ... | `SrfiHashPrimitives.java` |
| GEN: generators and streams | 158, 221, 41, 127, 171, 196, 190 | `SrfiGenPrimitives.java` |
| NUM: numbers and bits | 151, 60, 141, 143, 144, ... | `SrfiNumPrimitives.java` |
| VEC: vectors and bytevectors | 133, 43, 160, 4, 66, ... | `SrfiVecPrimitives.java` |
| STR: strings and text | 14, 129, 175, 13, 130, 152, ... | `SrfiStrPrimitives.java` |
| FMT: formatting | 48, 28, 54, 272, 165, 166 | `SrfiFmtPrimitives.java` |
| REC: records, conditions, boxes | 99, 131, 136, 137, 150, ... | `SrfiRecPrimitives.java` |
| EXP: expander | 139, 188, 212, 206, 147, ... | `SrfiExpPrimitives.java` |
| CTL: control | 226, 248 | `SrfiCtlPrimitives.java` |
| IO: ports, OS, time | 193, 112, 176, 174, 19, ... | `SrfiIoPrimitives.java` |
| ARR: arrays | 231, 179, 63, 47, 164, 25 | `SrfiArrPrimitives.java` |
| RDR: reader syntax | 169, 267, 270, 58, 163, ... | `SrfiRdrPrimitives.java` |
| MISC | 37, 172, 173, 215, 234, ... | `SrfiMiscPrimitives.java` |
| THR: threads | 18, 21, 230, 120, 216, 226's threads | `SrfiThrPrimitives.java` |

## Layout

```
MODULE.bazel               Bazel modules, TRUFFLE_VERSION, Maven artifacts (locked in maven_install.json)
BUILD.bazel                the scheme, scheme.launcher modules (jars), the prelude image, bazel-bin/scheme, bazel-bin/scheme-native
bazel/                     the GraalVM toolchain (graalvm.bzl), module jars and the native library (java_module.bzl),
                           bazel-bin/scheme's checks (launcher.bzl), chibi-scheme (chibi.bzl), lint tests (lint/),
                           platforms (platforms/: Linux remote, macOS here)
flake.nix, flake.lock      dev shell: bazel, Python, gh, chibi-scheme, GraalVM 25.6
.buildkite/                CI: the pipeline and its pre-command hook
src/reader/                reader + datum labels
src/compiler/              expander + core AST -> Bytecode DSL builder calls
src/runtime/               Bytecode DSL root + operations, continuations
                           (Capture, Segment), trampoline, DynEnv
src/builtins/              leaf primitives only (see rule 1)
src/prelude/               standard libraries (.sld) and prelude Scheme code
src/srfi/                  the SRFIs' libraries (.sld), loaded on first import, and their name table (design.md D21)
src/launcher/              host-side embedding: the `scheme` launcher, the conformance runner
src/isolate/               the polyglot isolate library as an engine resource (//:scheme_isolate, ISOLATED and UNTRUSTED)
tests/r7rs/                chibi suite, vendored, read-only (see its README)
tests/r7rs-larceny/        Larceny's R7RS suite, vendored, read-only (see its README)
tests/srfi/                each SRFI's own tests, vendored, read-only (see its README)
tests/srfi-ours/           SRFI tests of ours, the drivers every SRFI's run through, the runner's fixtures (see its README)
bench/r7rs-ecraven/        ecraven's R7RS benchmarks, vendored, read-only (see its README)
bench/r7rs-larceny/        Larceny's R7RS benchmarks, vendored, read-only (see its README)
bench/postlude.scm         our postlude for them; bench/README.md: running, failures
tests/lib/                 test-only libraries, on the tests' library path alone: the (chibi test), (tests scheme test),
                           (chibi) and (tests rnrs) shims, R7RS-large's (scheme comparator) and (scheme sort) and
                           a stand-in (srfi 126) for SRFI 125's test, and (tests parts), which runs a test in parts
tests/harness/             the `bazel run //:r7rs` commands (main.py), the Python checks (check_*.py), the test macros (defs.bzl)
tests/driver/              Java test drivers: diff, spec and space programs, conformance sections, lint checks
tests/diff/                programs that must match chibi-scheme; add freely
tests/fuzz/                the differential fuzzer: random programs vs chibi-scheme (README.md: triage, chibi's known bugs)
tests/space/               programs run under small JVM limits (//tests:space)
tests/tools/               programs the tools tests debug and profile (tests/harness/tools.py names their lines)
tests/spec/                tail-call / continuation / depth cases; existing cases read-only
tests/scheme/test/         JUnit unit tests; add freely
docs/                      design.md (decisions), plan.md (milestones, status block), usage.md, embedding.md,
                           truffle-guidance.md and graalvm-configuration.md (GraalVM's guidance, audited),
                           upstream.md (Truffle bugs we work around), performance-research.md,
                           benchmarks.md (the comparative report, generated), srfi.md (every final SRFI, D21)
docs/examples/             programs and sources that docs/usage.md and docs/embedding.md run (the readme check)
```
