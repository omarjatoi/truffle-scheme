# Design

R7RS-small on GraalVM Truffle, built on the Bytecode DSL. Target: GraalVM CE
25.6 (Truffle 25.6.5.1), pinned by Bazel (D11).
Hard requirement: full R7RS-small conformance, including re-entrant multi-shot
continuations and proper tail calls.

Agents may change this document, decisions included, in a PR of its own that
says why (AGENTS.md). Use what GraalVM and Truffle provide wherever it fits;
full R7RS-small conformance comes first.

Performance priorities (the maintainer, 2026-11-18): the JIT and the native
image are how most people will run this implementation, so their
performance is the primary goal, first runs and steady state both. The
interpreter must not be slow or rest on poor design decisions, but a change
that makes the JIT or the native image faster at some cost to the
interpreter is an acceptable trade. Weigh measurements in that order: JIT
and native first, interpreter after.

docs/truffle-guidance.md checks the runtime against GraalVM's own guidance
(the Partial Evaluation page, its further reading, and the Bytecode DSL,
inlining, splitting and OSR guides): what each recommends, and whether we
follow it or deviate, with the decision below that says why.

---

## Architecture

### Calls and tail calls

- Every procedure is a Bytecode DSL root. Frame argument 0 is the closure;
  arguments follow it, and a rest argument is packed in the callee prologue.
- **Tail calls** are ours to implement, because Truffle has no guest tail
  calls. (`@GenerateBytecode(enableTailCallHandlers)` is about how the
  interpreter dispatches its own bytecode handlers, not about guest calls.)
  A tail call returns a `TailCall(procedure, args)` marker (while no tool is
  attached, its argument array alone: "Calls Truffle doesn't inline",
  below). Every non-tail call site runs a trampoline loop: call, and while
  the result is a tail call, perform it. Tail calls never grow the Java
  stack.
- **Primitives run in place (M5-09).** A call, in tail position or not, whose
  procedure is a leaf primitive that returns a value runs the primitive at the
  call site, with a node of the site's own and no Truffle call, `TailCall` or
  argument copy; its errors are raised in the calling frame (D8). Only the
  primitives that transfer control (`apply`, `call/cc`, `eval`, `load`, and
  the continuation internals) are still called. A trampoline's caches run
  them in place too (M10-03): the tail call that `apply` returns, and one
  that a tail site past its own cache returns, which the trampoline used to
  call through the primitive's root. An entry of the trampoline's cache holds
  either a call node or, for such a primitive, a node of its own, so a tail
  call of a closure checks no more entries than before. Only a site that
  has cached four primitives, or a trampoline past its cache, calls the
  primitive's root. That root doesn't say it is trivial
  (`RootNode.isTrivial`): many primitives loop
  (`+` and `vector` over their arguments, `string<?` over the characters),
  and Graal prints a performance warning on the program's standard error each
  time it inlines a root that says so but has a loop: about 200 in a run of
  ecraven's `scheme`.
  - *Why in the trampoline (M10-03).* Truffle defines a trivial root as one
    that *"never contains loops"* (`RootNode.isTrivial`'s Javadoc), so the
    flag was wrong for those primitives (#195 removed it). But Graal's
    inlining policy expands and inlines a trivial callee outside both its
    exploration and inlining budgets (`DefaultInliningPolicy`), and tier 1
    inlines only those; without the flag, the trampoline's direct calls of
    `string<?` in ecraven's `scheme` (its interpreter's `((oper rte) a b)`,
    past `MakeTailCall`'s cache) competed for the budget: in a run's tier-2
    compilations, `string<?` was cut off 251 times and inlined 68 (with the
    flag, 214 inlined, none cut off), so each cut-off one was a Truffle call
    from compiled code. Run in place, it is no call at all: the call trees
    have no `string<?` node, and a traced run's tier-2 code was 1.7 MB
    against 3.4 MB (101 compilations against 129). Interleaved, 5 rounds of
    10 iterations at the report's counts (load 5-8, medians): `scheme`'s
    iterations 6-10 took 368 ms, against 414 before M10-03 and 391 before
    #195 (`e70adbb`), and its iterations 2-3 488 against 571 and 545;
    `compiler`, `peval` and `conform` within 1% of before M10-03; a loop of
    `(apply + args)` and `(apply vector args)` the same once compiled, its
    iterations 2-3 1.06 times (as before #195).
    *Rejected:* trivial for loop-free primitives only (a `PrimitiveSpec`
    flag): `string<?` loops, so `scheme` gains nothing; `forceInlining()` on
    the trampoline's calls of primitive roots (#195): it restored the
    inlining but not the time.
  - *Measured and not kept (M11-05).* #215's two follow-ups, each against
    main, with main against a copy of itself as the noise floor:
    interleaved, 8 rounds in a rotating order, fresh JVMs, 10 iterations
    at the report's counts (load 4.7-10.0 at every run's start and end; 6
    runs that ended above 10 were run again), medians of the per-round
    ratios of iterations 6-10.
    - `Call` with the trampoline's one-entry shape: `doPrimitive` folded
      into `doDirect`, each entry a primitive's node or a call node, the
      closure path kept behind `@InliningCutoff` in a method of its own.
      `scheme` 1.007 (A/A 1.004), `peval` 1.012 (1.000), `conform` 1.014
      (1.003), `compiler` 1.000 (1.024), `mazefun` 0.999 (0.996), the
      `apply` loop above 0.992 (0.999): no gain. It also costs a site
      that goes megamorphic its primitives in place, which `doPrimitive`,
      not replaced by `doIndirect`, keeps.
    - Primitives in place past a trampoline's cache: `doIndirect` runs a
      primitive that only returns values through an inline cache of its
      own (four entries, then its root). None of the five programs takes
      that path: a counter in the indirect calls of the trampolines and of
      `Call` (interpreted and compiled, at the counts above) counted no
      primitive, in `scheme` either; its megamorphic caches see only
      closures (its interpreter's `gen-*` closures). `scheme` 1.009,
      `peval` 0.998, `conform` 1.018, `compiler` 1.001, `mazefun` 1.000,
      `apply` 1.003. A loop made for it (a site whose tail calls are four
      closures and the four primitives past `MakeTailCall`'s cache, so its
      first cache goes megamorphic) gained 0.982 against the A/A 0.989
      (2-3: 0.961 against 1.008), and its first iteration was 1.056.
- **The hottest primitives are operations of their own (M7-03).** A call of
  `car`, `cdr`, `cons`, `null?`, `pair?`, `eq?`, `not`, `+`, `-`, `*`, `/`,
  `quotient`, `remainder`, `modulo`, `=`, `<`, `>`, `<=`, `>=`, `zero?`,
  `vector-ref`, `vector-set!` or `vector-length` with the number of arguments
  the operation takes (two for the arithmetic and the comparisons) compiles
  to a Bytecode DSL operation
  (`Intrinsics`) that takes the arguments as operands: no argument array, no
  `Call`, no capture check after it. Its specializations return `long`,
  `double` or `boolean`, and the root has the DSL's boxing elimination for
  those types, so a fixnum or flonum stays unboxed from one operation to the
  next, in locals (a loop's variables), and out of a `long[]` or `double[]`
  vector (M5-06); an `if` whose test is a predicate's operation branches on
  its boolean without `Truthy`. A case a fast path doesn't take (a bignum or
  rational, mixed exactness, an overflow after the first, a store that
  generalizes a vector, an error) goes to the primitive's own node, as a call
  runs it in place, so the primitive alone defines the semantics.
  - Only a call of the primitive's own variable is compiled this way: one of
    the primitives' cells (`GlobalCell.isFixed`), which every library and
    program that uses `car` imports. Its value can't change: assigning an
    imported variable is a syntax error, and a definition makes a new
    variable (D7, D15), so `(define (car x) ...)` in a program or at the REPL
    binds a variable of its own, which is called. So the operations need no
    guard and no way back to a call; defining or assigning a fixed cell is an
    internal error. A variable of the program's that holds a primitive
    (`(define first car)`) is called, and its primitive run in place.
  - An error is raised in the operation's frame (D8): its generic path stores
    the bytecode index, so the frame's location is the expression, and calls
    `raise` as a call site would. `raise` never returns (§6.11), so when it
    comes back with a capture (a handler invoked or captured a continuation,
    torture, a spill), the frame can't and needn't suspend in the middle of an
    expression: the operation throws `AbandonedFrame` and the root returns
    the capture (`interceptControlFlowException`), with no segment of the
    frame, which nothing could resume. In tail position the error leaves the
    frame for the call site that called it, as from a primitive a tail call
    runs in place (M5-09).
  - *Rejected:* guarding each operation on the cell's assumption with a
    generic call to fall back to, which needs the arguments twice (evaluated
    into locals, or the code emitted twice) and a branch per call; keeping the
    `CallSite` capture check after each operation, which loses boxing
    elimination at every one and costs three instructions (on `fib` and `tak`
    in the interpreter, both measured 13-38% slower than a bare operation);
    a `TryCatch` around each root's body whose handler raises the error, since
    every exception that passes through is then rethrown from the handler,
    whose index becomes the frame's location in the stack trace.
- **`case` compares in place (M8-05).** `case` expands to `memv` of each
  clause's quoted datums (prelude `syntax.scm`). A call of `memv` or `memq`
  (the primitives' own cells, as above) with a quoted proper list of at most
  16 datums compiles to `eq?`'s operation against each datum in turn, and its
  value is the primitive's: the tail of the list whose car matched, or #f
  (`ConstantMember`). For `memv` every datum must be one that `eq?` compares
  as `eqv?` does, so not a bignum, a ratio or an exact complex number. Calling
  the primitive ran its loop behind a boundary with `eqv?`'s generic
  comparison, once per clause: 57% of `lattice`'s time, which this halved.
  A call of `assq` or `assv` with a quoted proper alist of at most 16 pairs
  (for `assv`, no bignum, ratio or exact complex key) is compiled the same way
  (M9-05), but to one operation, `Assoc`, rather than a chain of `Eq`s: its
  constant operand is the alist, and its node keeps the keys and entries in
  compilation-final arrays, so compiled code compares one after another, and
  the interpreter runs the loop in Java. A chain of `Eq`s, a few instructions
  an entry, made the interpreter slower than calling the primitive: on a
  table lookup of 7-8 entries per iteration, 1.10× the time with a chain,
  0.88× with the operation; JIT, first iteration 0.52× and steady 0.33×.
  No benchmark program calls either with a quoted alist.
- **Inline caches for tail calls, and splitting (M5-10).** Each non-tail call
  site (and each prompt) has a trampoline node of its own, `Trampoline`, with
  a 4-entry `DirectCallNode` cache keyed on the tail-called procedure's call
  target, so a procedure reached by a tail call can be inlined into the site
  and its `TailCall` scalar-replaced. The first tail call that comes back and
  the ones after it have separate caches (M7-01), so a chain of tail calls
  (`map` → its loop → `reverse`) is compiled once per site, not twice. A call
  site that goes megamorphic (its own procedure, or the first tail call)
  reports polymorphism, so Truffle splits the procedure it is in per caller;
  the cache of the tail calls after the first holds 12 (8 from M8-05, 12
  from M12-05; it never reports, so it causes no splits): continuation-passing
  code returns every call of a continuation to one site's trampoline, and
  `cpstak`'s five procedures there were all called indirectly, with
  Truffle's argument profiling on each call, past a cache of 4, and
  `graphs`' 9 to 12 at each of its two such sites past a cache of 8
  (M12-05, below);
  up to the cache limit the site inlines what it has seen and doesn't report,
  since each split is another compilation (25.5's Bytecode DSL can't compile
  `@ReportPolymorphism` on an operation, so the cache initializer reports).
  - *Measured and not kept: a cache past its limit keeping what it holds
    (M13-05).* Past its limit a cache drops every entry for one
    `IndirectCallNode` (the DSL's `replaces`, as Truffle's guides write a
    call node), so a dispatcher that tail-calls one of 13 procedures, past
    the later tail calls' cache of 12, makes every one of the site's later
    tail calls indirect. Kept, the entries go on calling (and inlining)
    what the cache holds, and only the rest is called indirectly. Counted
    per site in a test build (D17, "The native launcher's steady state"),
    the trampolines' caches keeping their entries took an iteration's
    indirect calls from 1,959,983 to 960,003 in ecraven's `scheme`
    (`comp-vals`' later tail calls, 13 `gen-*` procedures: 1,009,980 to
    10,000), 706,931 to 132,503 in `dynamic`, 234,164 to 52,599 in
    `compiler` and 277,599 to 251,400 in `peval`. But no program got
    faster. Interleaved with `main` (`c4bcf4b`) and an A/A copy of it, 4
    rounds in a rotating order, a fresh process per run, 5 iterations at
    the report's counts, `-Xmx2g`; the load read at the start and every
    second, 4.7 to 9.2 (one run that passed 10 run again). `main`'s
    medians in seconds, and the medians of the per-round ratios to it
    (A/A, kept), steady state (best of iterations 2-5) / first iteration:

    | | JIT: `main` | A/A | kept | Native: `main` | A/A | kept |
    |---|--:|--:|--:|--:|--:|--:|
    | `scheme` | 0.347 / 0.928 | 0.99 / 1.00 | 1.01 / 1.00 | 0.453 / 1.013 | 1.00 / 1.03 | 1.01 / 1.00 |
    | `dynamic` | 0.281 / 1.121 | 1.00 / 1.02 | 1.03 / 1.07 | 0.415 / 0.998 | 0.98 / 1.00 | 1.02 / 1.06 |
    | `compiler` | 0.334 / 1.577 | 1.02 / 1.02 | 1.06 / 1.00 | 0.529 / 1.604 | 0.98 / 0.99 | 1.03 / 0.99 |
    | `peval` | 0.341 / 1.041 | 0.99 / 0.99 | 1.00 / 0.99 | 0.370 / 0.915 | 1.00 / 0.98 | 0.95 / 0.96 |
    | `graphs` | 1.494 / 1.891 | 1.03 / 0.99 | 1.00 / 1.00 | 1.560 / 1.785 | 1.02 / 0.99 | 1.01 / 1.00 |
    | `conform`, `slatex`, `nucleic` | | | within the A/A pairs' | | | within them |

    A million indirect calls fewer an iteration didn't move `scheme`'s
    0.35 s beyond 2%, so an indirect call costs under about 10 ns there, JIT
    and native; and the entries kept compiled code larger (`dynamic`'s
    first iteration 1.06-1.07, `compiler`'s steady state on the JVM 1.06
    against an A/A of 1.02). The call site's own cache (`Call`) keeping
    its entries too cut more (`scheme` 140,001, `peval` 36,200), but
    compiled immediately, Larceny's `write` section failed every time:
    `call-with-values`' `(producer)` site, megamorphic over the section's
    test thunks, kept inlined the four it saw first, which never ran
    again, and changes in what they call recompiled `call-with-values`
    into the same code, until Truffle's deoptimization cycle detection
    (from 15 compilations of a call target,
    `compiler.DeoptCycleDetectionThreshold`, no compilation identical to
    an earlier one) bailed out for good ("Deopt taken too many times"). A
    call site's procedures are often passed in, so the ones it saw first
    are no better than the others. With only the trampolines' entries
    kept, every test passed (`bazel test //...`, and `test --compile`,
    `--torture` and `--torture-owned`).
  - *Measured and not kept: the second tail call out of the loop too
    (M13-08).* A chain of tail calls keeps only its first request virtual:
    the ones after it go through the loop's phi, so their argument arrays
    are allocated and their fixnums boxed (`matrix`'s row arithmetic:
    `coef-+`, then `reduce`, then `mod`; bench/README.md, "`compiler`,
    `matrix` and `dynamic`"). A second cache out of the loop
    (`Trampoline.run` calls the second tail call through a `TailCalls` of its
    own before the loop, which doesn't report polymorphism, as the loop's
    doesn't) kept the arrays of a chain of two virtual: `matrix`'s `fold`
    callback compiled to 1,540 nodes instead of 1,920, with no argument
    array left. Every test passed (`bazel test //...`, with
    `StableWarmupTest`'s cache sizes changed to three caches). Measured with
    the kept changes of bench/README.md as the base (A/B below, the steady
    state / first iteration, the medians of each round's ratio):
    `matrix` 0.86 / 1.03 on the JVM and 0.87 / 1.05 natively, but `compiler`
    1.01 / 1.01 and 1.04 / 1.02 (its A/A pair 0.97-1.03), `dynamic` 0.99 /
    1.04 and 0.99 / 1.05; on `bench-check`'s 20 JIT programs a geometric
    mean of 1.00, steady state and first iteration, JIT and native, with no
    program beyond its A/A pair's spread but `parsing`'s first iteration on
    the JVM (1.16) and its native steady state (1.05). One program's gain
    against a loss on the largest compilation of the three, so the loop
    keeps one peeled call. Peeling only at sites whose tail calls come back
    in chains would be the way back to it.
  - *Measured and not kept: a larger inlining expansion budget (M13-07,
    M13-08).* M13-07 found `fibc`'s last-tier compilation reaching
    `compiler.InliningExpansionBudget` (12,000) sooner since #237, and
    20,000 giving `fibc` back its time and costing `peval` 1.07. Measured
    again with 16,000 and 20,000 (measured as below): `matrix` 0.97 and 0.96 of the
    base on the JVM, 0.96 and 0.95 natively, `dynamic` 0.96 and 0.95, 0.98
    and 0.97, but `compiler` 1.00 and 1.06 on the JVM and 1.10 and 1.18
    natively; over `bench-check`'s
    20 programs, 20,000 had a geometric mean of 1.01 on the JVM (`quicksort`
    1.13, `fibc` 1.04, `parsing` 1.04) and 1.00 natively, with `fibc` 0.97
    there. It is an engine option an embedder's engine wouldn't take from
    the launcher, and an experimental one (`--experimental-options`), so
    the default stays.
  - *How these were measured.* Copies of each build (the module path's
    jars, the native launcher and its library) and the budgets as options
    of the base build, interleaved in a rotating order, a fresh process per
    run, with an A/A copy of the base; the 1-minute load read at each run's
    start and every second while it ran, and a run that passed 10 left out.
    `compiler`, `matrix` and `dynamic` at the report's counts, 5
    iterations, 6 rounds (249 runs kept, load 6.6-9.9); `bench-check`'s 20
    JIT programs as it runs them (25 iterations, the median of the last 10;
    natively the same program and input with `--vm.Xmx2g`), 3 rounds (599
    runs kept, load 3.9-9.2).
- **Calls Truffle doesn't inline (M13-04).** Where a callee isn't inlined
  (a recursion, the inlining budget, a megamorphic site), a tail call it
  makes comes back across the call to the trampoline that called it, as
  its request. That was a `TailCall` and its argument array, both
  allocated: in JFR's allocation samples (#298) 59% (arrays) and 25%
  (`TailCall`s) of `sboyer`'s 9 GB an iteration, 53% and 24% of `graphs`'.
  Two changes, each measured on its own (below):
  - *A tail call's request is its argument array* while no tool is attached
    (`SchemeLanguage.noTags`): `MakeTailCall` returns the array, whose
    element 0 is the procedure, as in a `TailCall`'s; an `Object[]` is
    never a Scheme value. One allocation instead of two where a request
    crosses a call. With a tool attached it is a `TailCall`, which tools
    show as `#<tail call (g 2)>` (M6-05), and the primitives that request a
    tail call (`apply`, `eval`, `call/cc`'s receiver) return one; every
    trampoline and the prompts' driver take both (`TailCall.argumentsOf`).
  - *A box keeps a fixnum unboxed.* An assigned variable's box (D2) keeps a
    `long` that `BoxSet` stores from an unboxed operand in a field of its
    own, which `BoxRef` reads as a `long` (both specializations, so a box
    that has held something else costs a load and a compare); anything else
    boxes it on the way out (`Box.get`). `sboyer`'s `rewrite-count`, a
    letrec* counter its closures share, allocated a `Long` on each
    increment, 12% of its bytes. A box is 8 bytes larger (24).
  - *Measured and not kept: an entry per procedure* (the task's "a root
    that isn't inlined running its tail calls in a trampoline of its own").
    A procedure that makes a tail call other than a loop's jump back is
    called from non-tail call sites through an internal root of its own
    that calls it, always inlined (`DirectCallNode.forceInlining`), and
    runs the trampoline the call site ran: where Truffle doesn't inline the
    entry, its compilation still has the procedure and its tail callees,
    so no request crosses a call. The procedure's frame has returned when
    its tail call is made, so stack traces, error locations, the debugger
    and `sandbox.MaxStackFrames` were unchanged, every test passed, and it
    gave the most where calls aren't inlined (`sboyer` 0.89, `graphs` 0.81
    alone; 0.81 and 0.76 with the two changes above). But each procedure
    that makes tail calls is compiled twice, as itself (a tail callee) and
    as its entry, and a first-tier compilation, which inlines nothing, not
    even a forced call, makes each such call two: `compiler` made 1,170
    compilations instead of 827, and its steady state was 1.21 times as
    long (1.36 with the two changes; 1.27 still at its twelfth iteration),
    `deriv`'s first iteration 1.15. Two ways around that, also measured:
    - *An entry only once a procedure's own last-tier compilation returns a
      request* (an `Assumption` per procedure, which call sites that cached
      it depend on): each switch invalidates the procedure and its callers'
      compiled code, `compiler` 290 times (1,589 compilations), and the
      warm-up tests that check that compiled code isn't invalidated failed
      (`SplitRecompilationTest`, `ResumedLoopRecompilationTest`,
      `TrampolineLoopRecompilationTest`).
    - *A clone of the entry per call site* (`DirectCallNode.cloneCallTarget`,
      so that its trampoline's caches are the site's, as before): more
      compilations still, `compiler` slower than with one entry.
    Not compiling entries at the first tier (`prepareForCompilation`
    returning false) left them uncompiled at the last tier too.
  - *Rejected:*
    - The procedure running its own tail calls (`MakeTailCall` with a
      trampoline of its own), told apart from a trampoline's tail callee,
      which must return its request, by the low bit of the stack use
      (`SchemeContext.stackUse`, odd in a loop's callees). As little
      allocation (`sboyer` 5.1 GB an iteration against 8.1), but the frame
      that made the tail call stays on the stack while the call runs: it
      shows in stack traces and moves error locations (`EmbeddingTest`: an
      `exit` in tail position was located in the procedure that
      tail-called it), it keeps that frame's variables alive
      (`tail-lazy-*` ran out of heap), and a recursion through a tail call
      holds two frames a level: 28 tests failed. `deriv` 1.19.
    - The same only where the procedure is the root of a compilation
      (`CompilerDirectives.inCompilationRoot()`), so the interpreter and
      its stack traces are as before: the interpreter never runs that path,
      so it never fills the trampoline's cache, and compiled code that
      reaches it deoptimizes each time, a cycle (`sboyer` 50-90 s an
      iteration; Graal: "Deopt taken too many times").
    - The trampoline's argument array reused across its loop's calls (a
      spare array per length in the loop's frame, taken only when no
      capture could have kept the callee's frame and no tool is attached):
      copying an inlined callee's virtual array into the spare one
      materializes it, so nothing is saved (`cpstak` 76.7 GB an iteration
      either way).
    - The tail call's arguments in the procedure's own argument array where
      the arity allows: the hot tail calls' doesn't (`sboyer`'s `rewrite`,
      1 argument, to `rewrite-with-lemmas`, 2, and `rewrite-args`, 1, to
      `scons`, 3; `cpstak` alternates 4 and 1), and a frame's copy shares
      its original's array (`PromptDriver.copy`, rule 3), by which tools
      tell frames apart (`isSameFrame`). Not built.
  - *Measured.* Each prototype in a copy of its build, interleaved with
    `main` (`ec70c8d`) and an A/A copy of it, 3 rounds in a rotating order,
    a fresh JVM per run, 5 iterations at the report's counts, the launcher's
    options and `-Xmx2g`, on an Apple M3 Max shared with other work; no run
    started or ended at a 1-minute load above 10 (2.2 to 9.4). The medians
    of each round's ratio to `main`, steady state (the best of iterations
    2-5) and first iteration:

    | JIT, steady / first | A/A | request is the array | box keeps a fixnum | entry | entry, array, box | low bit |
    |---|--:|--:|--:|--:|--:|--:|
    | `sboyer` | 1.03 / 1.01 | 0.91 / 0.94 | 0.98 / 0.97 | 0.90 / 0.90 | 0.81 / 0.84 | 0.96 / 0.90 |
    | `graphs` | 0.99 / 0.98 | 0.87 / 0.89 | 0.98 / 0.98 | 0.81 / 0.85 | 0.76 / 0.81 | 0.94 / 0.90 |
    | `ctak` | 1.00 / 1.00 | 0.92 / 0.92 | 1.01 / 1.00 | 0.99 / 1.00 | 0.91 / 0.92 | 0.94 / 1.01 |
    | `fibc` | 0.98 / 0.99 | 0.93 / 1.01 | 1.00 / 1.01 | 0.99 / 0.99 | 0.94 / 0.99 | 0.97 / 1.14 |
    | `cpstak` | 1.01 / 1.00 | 0.99 / 1.07 | 1.00 / 1.08 | 0.99 / 1.01 | 0.99 / 1.00 | 0.99 / 1.12 |
    | `deriv` | 0.97 / 0.99 | 0.99 / 0.98 | 0.98 / 0.99 | 0.97 / 1.15 | 0.95 / 1.10 | 1.19 / 1.04 |
    | `compiler` | 1.06 / 1.01 | 1.05 / 0.96 | 1.07 / 0.97 | 1.21 / 1.01 | 1.36 / 1.06 | 1.08 / 1.02 |

    In JFR's allocation samples (`-XX:StartFlightRecording`, settings
    `profile`), gigabytes an iteration over the 5, `main` / the two changes
    kept / with the entry: `sboyer` 8.1 / 5.0 / 3.9 (the `TailCall`s' 1.4
    and the `Long`s' 1.2 gone), `graphs` 11.7 / 9.6 / 8.5, `ctak` 11.6 /
    9.2 / 9.2, `fibc` 0.73 / 0.56 / 0.57, `compiler` 0.94 / 0.66 / 0.89,
    `cpstak` 82.5 / 76.6 / 76.6, `deriv` 1.9 / 2.1 / 2.0. `cpstak`'s are the
    arrays and closures that cross its trampoline loop's back edge (M12-05),
    which none of these touches.
  - *Its cost* (M14-14, bench/README.md "What got slower over M13"): every
    trampoline now asks each call's result `instanceof Object[]` before
    `instanceof TailCall`, a check of any reference array where the other is
    one class compare. `mperm`'s computation is 1.04 times as long (on the
    JVM, with a young generation that never fills), and at `-Xmx2g` its
    full collections fall elsewhere: first iteration 1.27, steady state
    1.20, the five iterations' total 0.97. Checking the exact class instead
    gave `mperm`'s computation back, but cost `fibc`'s JIT steady state 1.04
    and `sboyer`'s native first iteration 1.03, so it isn't kept; M17-06
    has the calls it is on.
- **Calls that name the callee's root class: measured and not kept
  (M13-10).** Truffle 25.6 (GR-72833) adds
  `DirectCallNode.call(Class<? extends RootNode>, int, Object[])`,
  `IndirectCallNode.call(RootNode, int, Object[])` and
  `RootNode.call(Node, int, Object[])`. While the callee isn't compiled,
  such a call (`OptimizedCallTarget.callRoot`) runs the callee's root in the
  caller's host frame instead of going through the call target's boundary
  stub (`callBoundary`) and its profiled entry (`profiledPERoot`). With the
  root's class known, the host compiler can also call the root's `execute`
  directly. A compiled callee is called as before.
  - *What was built.* Every site that calls a procedure or resumes a frame
    used them (branch `M13-10-call-root-class-prototype`). `Call.doDirect`
    passed `SchemeRootNodeGen.class` and the call's `$bytecodeIndex`, and
    `doIndirect` passed the root cast to `SchemeRootNodeGen`; each cache
    entry kept a flag for whether its target was a procedure's root, and
    called any other root untyped (a called primitive, an escape or prompt
    procedure). The trampolines' caches and `PromptRootNode`'s body did the
    same with an index of -1. `PromptDriver`'s resumes used
    `ContinuationRootNode.class`, because the DSL's continuation root class
    is private to `SchemeRootNodeGen`, and they made sure the root had its
    call target first, since a root without one makes the typed overloads
    throw. The call path's `@InliningCutoff` stayed (`HostInliningCutoffTest`).
    A test that recorded the Java stack from a host function the program
    called showed each site entering its interpreted callee through
    `callRoot` and not `callBoundary`. Every test passed, and so did
    `test --compile`, `--torture` and `--torture-owned`.
  - *Measured.* The prototype (`604864a`) was interleaved with `main`
    (`92cac7a`) and an A/A copy of it, each build copied out of `bazel-out`,
    over 3 rounds in a rotating order with a fresh process per run.
    Bench-check's code ran its 25 cases plus `sboyer` (input 4) and `graphs`
    (10 and 8 iterations). The native launcher ran the same programs with
    `--vm.Xmx2g`. Steady state is bench-check's metric, the median after the
    warm-up; first is iteration 1. The load was sampled during every run and
    peaked at 1.6 to 9.9: no run was left out, and 3 were retried. The table
    gives `main`'s medians in ms and the medians of the per-round ratios to
    it, steady / first:

    | | JIT: `main` | A/A | typed | Native: `main` | A/A | typed |
    |---|--:|--:|--:|--:|--:|--:|
    | `fib` | 39.0 / 189.1 | 1.01 / 0.99 | 1.01 / 1.00 | 22.9 / 45.2 | 1.00 / 1.00 | 1.00 / 0.99 |
    | `tak` | 54.0 / 321.4 | 0.97 / 0.94 | 1.02 / 0.93 | 26.2 / 90.8 | 1.01 / 1.01 | 0.99 / 1.01 |
    | `cpstak` | 97.2 / 310.9 | 1.00 / 0.91 | 1.00 / 1.05 | 99.9 / 164.0 | 1.00 / 1.01 | 1.00 / 1.01 |
    | `deriv` | 94.0 / 453.6 | 1.00 / 0.96 | 0.99 / 0.96 | 114.0 / 287.5 | 1.00 / 1.01 | 1.00 / 1.04 |
    | `peval` | 98.8 / 648.9 | 0.98 / 0.98 | 1.46 / 0.98 | 97.0 / 397.5 | 1.00 / 1.00 | 1.07 / 1.04 |
    | `ctak` | 86.8 / 263.5 | 1.00 / 1.00 | 1.01 / 1.00 | 92.0 / 153.2 | 1.00 / 1.01 | 1.00 / 1.03 |
    | `fibc` | 53.6 / 219.4 | 1.00 / 1.00 | 1.01 / 1.01 | 50.1 / 111.7 | 1.01 / 0.99 | 1.00 / 1.00 |
    | `sboyer` | 634.6 / 1086.0 | 1.00 / 0.98 | 1.01 / 1.00 | 738.5 / 1090.6 | 1.01 / 1.00 | 1.02 / 1.01 |
    | `graphs` | 4382 / 4996 | 0.99 / 0.95 | 1.00 / 0.98 | 4807 / 4762 | 1.01 / 1.01 | 1.01 / 1.01 |
    | `fib-interpreter` | 80.7 / 182.3 | 1.00 / 0.98 | 0.96 / 1.03 | | | |
    | `tak-interpreter` | 50.1 / 157.3 | 0.98 / 1.01 | 0.97 / 1.04 | | | |
    | `deriv-interpreter` | 80.1 / 198.9 | 1.04 / 0.97 | 0.96 / 1.01 | | | |
    | median of all cases | | 1.00 / 0.98 | 1.01 / 1.00 | | 1.00 / 1.00 | 1.00 / 1.01 |

    Nothing got faster beyond the A/A pair's noise: not the native
    launcher's first iterations, where the gain was expected, nor the calls
    Truffle doesn't inline (`sboyer`, `graphs`). Only the JVM's
    interpreter-only cases moved, by 0.96-0.97 in steady state, and their
    first iterations went the other way. `peval`'s steady state got worse
    in 2 of 3 rounds on the JVM (164 and 146 ms against 92-106 for both
    copies of `main`), and natively by 1.03-1.10 in each round. So the
    compiled code didn't stay the same. A likely cause, not checked: in
    compiled code a typed call goes through `callRoot`'s
    `call(location, bci, args)`, which profiles exceptions in the call
    target, shared by all its callers, where the untyped call profiles them
    in the call node.
  - *Why so little.* An interpreted call of ours does much more than
    Truffle's entry: the stack budget, the first descent's bookkeeping, the
    hand-off of the arguments, the trampoline, and the capture check after
    it ("The interpreter's first runs", M10-02). The stub and the profiled
    entry that the typed call skips are a small part of that. Most calls in
    the native launcher's first iterations are also already into compiled
    code, which a typed call reaches the old way. The explicit bytecode
    index saves only a stack walk's read of the frame, and nothing reads it
    on a hot path.
- **Rare paths stay out of compiled code (M7-01).** The spill at the depth
  limit (below) is behind a branch profile: a site that has never spilled
  compiles without it. It was about two thirds of every non-tail call site's
  machine code, and on GitHub's 4-CPU runners (CI's then; two compiler threads) the
  benchmarks' compilations didn't finish within the runs meant to measure
  compiled code.
- Self tail calls in named `let` and `do` compile to loops (back-edges, OSR).
  A root has the `While` they loop in only if its body has a tail call that
  can be one (M7-02): it costs two instructions per call.
- **A loop branches once per iteration (M8-04).** When a loop's body (a
  root's with self tail calls, or a contified loop's) is an `if` whose jumps
  back are all in one branch, the `if`'s test is the `While`'s condition
  (`LoopTest`, which also does `LoopHead`'s work), that branch its body, and
  the other branch follows the loop: `(if (< i n) (loop (+ i 1)) acc)` is
  `while (i < n) { i = i + 1 } return acc`. An iteration, and a call that
  returns from the other branch at once (`tak`'s leaves), branch once instead
  of twice. A statement's tags go around the test, so a breakpoint on the `if`
  is hit once per iteration, as before. An `if` whose test is `not`'s operation
  branches on its operand, with the branches swapped.
  It is worth less than the instruction count suggests: in the interpreter
  (`engine.Compilation=false`, the report's interpreter counts, a fresh JVM
  per run, interleaved), the six programs that run longest took 0.985 times as
  long (`cpstak` 0.96, `takl` 0.975, `tak` 1.005, one run each) and 45 shorter
  ones 0.996 times (2 rounds, noise); with the JIT, 20 programs' first
  iterations 1.006 times and steady states 1.002 (2 rounds, noise). `tak`'s
  leaves run 8 instructions instead of 11 and take as long: an instruction the
  host compiler predicts well costs next to nothing beside the call.
- **Loops of the root that enters them (M7-02).** A named `let`, a `do`, or a
  body's one internal procedure, entered in tail position, whose variable is
  only ever called, in tail position of its own body, is *contified*
  (`Closures`): its parameters are locals of the root it is in, bound as a
  `let`'s are, and its body is a `While` there. Entering it and looping make no
  closure, no `TailCall` and no call; a boxed parameter gets a fresh box each
  iteration, as a call would give it. A loop whose body makes a non-tail call of
  a procedure it can't know (a parameter, a computed procedure, or `apply`)
  stays a procedure of its own: that call site is the one that goes
  megamorphic, and as a small root of its own Truffle can split it for each
  caller, where the root that enters it would often be past the splitting limit
  (`map`'s and `for-each`'s loops, which are named after them so traces show
  them as `map` and `for-each`).
  A call of an escape-only `k` (`%call/ec`'s, "Continuations" below) doesn't
  count (M9-05): it always runs the same escape procedure, which never returns
  to the loop. `EscapeAnalysis` needs the contified loops, so `Closures`
  contifies these after it, and resolves the unit again; contifying a loop
  that refers to `k` keeps `k` escape-only, since such a loop's variable is
  only called. `puzzle`'s and `quicksort`'s `do` loops, which call `return`,
  are now code of the receiver. A fresh JVM per run, interleaved with the
  code before (Apple M3 Max, shared, load 6-10), medians of 5: `puzzle`
  (1000, 5 iterations) first iteration 2.32 to 2.64 s (1.14×, 13-22% in each
  of 5 pairs, and 7-17% in 10 more runs of 3 iterations), the steady state
  (best of iterations 2-5) 1.42 to 1.35 s (0.95×), the interpreter (count
  100) 0.93×; `quicksort` within noise (JIT
  first 1.02×, steady 0.99×, interpreter 1.00×). `puzzle`'s first iteration
  pays for compiling more, as with M5-04's escape (below): the receiver, with
  the loop in it, is what `trial`'s recursion inlines, and its tier-2
  compilation is 22,700 nodes and 1.29 s against the separate loop's 12,900
  and 0.78 s (`%call/ec`'s 21,700 and 0.92 s against 12,400 and 0.57 s),
  finishing 2.6 s into the run against 0.9 s; more compiler threads
  (`engine.CompilerThreads=6`) don't change that. Over 5 iterations the two
  take as long (medians 8.07 s against 8.10 s). Kept, as M5-04's escape was:
  the steady state and the interpreter gain, and the first iteration pays.
- **The trampoline reports loop counts (M7-02).** The tail calls a site performs
  count as iterations of a loop of the root it is in (`LoopNode.reportLoopCount`),
  as a self tail call's jump does, so a procedure called a few times whose sites
  perform many tail calls is compiled.
- **The trampoline's loop is a Truffle loop.** The tail calls after the first run
  in a `LoopNode` of the site's (`Trampoline.TailCallLoop`), whose state, the
  next tail call, is in an auxiliary slot of the frame (a slot the root's
  trampolines share: one runs at a time in a frame). So a long loop in a
  procedure entered once, such as a benchmark harness's loop, which performs
  every tail call of a CPS program, is compiled by Truffle's on-stack
  replacement once it passes `OSRCompilationThreshold` (100,352 iterations),
  with the site's caches inlined, and its iterations count toward compiling the
  root as before. A call outside the site's own (`raise` for an error) still
  trampolines in a Java loop.
  - *Why.* As a Java loop in the call operation, it ran in host code for as long
    as the procedure did, as fast as HotSpot had compiled it, and that depended
    on the host profile. The JIT warm-up (D17) ran `Trampoline.run` thousands of
    times with no tail call ever coming back, so HotSpot compiled it with the
    loop pruned; in `cpstak`, whose first iteration performs its 815 million
    tail calls in one call of the harness's trampoline, which started in
    HotSpot's interpreter, every OSR compilation of the loop HotSpot then asked
    for failed ("OSR entry point wasn't parsed", 505,507 times in 67 s), and the
    loop stayed interpreted: the first iteration took 72 s instead of 15.
  - *What it gives.* `cpstak` (its own count, 3 iterations in a fresh JVM,
    `-Xmx2g`, the serial collector, an Apple M3 Max; 2 interleaved rounds):
    11.2-11.4, 10.7-10.8 and 10.5 s an iteration, 33 s in all, against 71-89,
    18.4-18.5 and 10.1 s, 100-118 s in all (15.2 s first without the warm-up).
    The second iteration was still `main`'s host-run loop, after the warm-up's
    profile, and is compiled now. Before the later tail calls' cache held 8
    (M8-05), the compiled loop called `cpstak`'s five procedures indirectly at
    16-19 s an iteration. On the 24 programs of M8-03 with `takl` and `graphs`
    (the report's counts, G1, 3 interleaved rounds, medians), with that cache at
    8 on both sides, the first iteration's geometric mean was 1.013 times, the
    steady state's 0.997, whole processes' 1.004 (at 4: 0.980, 0.995, 0.994):
    noise. In the interpreter (7 programs, 5 rounds), 1.002 times: a root whose
    trampolines loop has an auxiliary slot, an array more in each of its frames.
  - *The slot holds the argument array (M12-05).* It holds the next tail
    call's argument array, whose element 0 is the procedure (as in every
    `TailCall`), not the `TailCall`. An OSR compilation's frame is the
    interpreter's, a real object, so what the slot holds is allocated: the
    `TailCall` that an inlined callee returned, which partial escape analysis
    would otherwise remove, was allocated on every iteration with its array.
    `cpstak`'s compiled loop (its schedule, `.cfg` dump: D1, "Representations
    chosen outside loops") allocated a `TailCall`, an argument array and a
    closure for each of its 815 million tail calls an iteration, about 120
    bytes each, 10 GB a second (the collector's pauses took 0.1 ms each,
    0.1 s in all: the cost is the allocation itself); now the `TailCall`'s
    24 bytes are gone. `TailCallCacheTest`
    measures a chain of two procedures in an OSR-compiled loop: 48 bytes a
    tail call, 72 before. Measured interleaved with an A/A pair of `main`
    (`27b7dd9`), 3 processes each, 5 iterations at the report's counts,
    load 3.3 to 9.7; the steady state (best of the later iterations,
    median of the processes) and the first iteration:

    | | JIT: `main`, A/A, this | Native: `main`, A/A, this |
    |---|---:|---:|
    | `cpstak` steady | 9.59, 9.69, **8.07** s | 9.86, 9.82, **8.32** s |
    | `cpstak` first | 11.70, 11.27, **10.16** s | 11.03, 11.22, **10.51** s |
    | `graphs` steady | 2.14, 2.14, 2.25 s | 3.20, 3.03, 3.21 s |
    | `ctak`, `fibc`, `deriv`, `mazefun`, `browse`, `nqueens`, `tak`, `fib`, `sboyer`, `compiler` | within the A/A pairs' differences | within them |
    | `peval`, `dynamic` steady | 0.35-0.37 and 0.26-0.27 against 0.39 and 0.29 s, in runs that spread 0.33-0.44 and 0.24-0.41 | 0.36-0.38 and 0.39-0.40 against 0.37 and 0.41 s |

    `graphs`' two megamorphic loops call their procedures indirectly, so
    the `TailCall`s are allocated by the callees either way, and the loop
    reads the array out of each: 5% on the JVM, which goes once those loops
    call directly (plan.md M12-05: with a larger cache, the two take as
    long).
  - *A cache of 12 for the later tail calls (M12-05).* `graphs` is
    continuation-passing code (`fold-over-perm-tree`'s `deeper` and
    `accross`), and two of its loops' trampolines (the `_-*-` loops at
    lines 411 and 433) saw 9 to 12 procedures each after their first
    tail call: past the cache of 8, they called every one indirectly, with
    Truffle's argument profiling (D17, "The native launcher's steady
    state"), and nothing was split, since that cache doesn't report. With
    12 they call directly (`StableWarmupTest`: twelve procedures after the
    first). With the cache as a system property, the steady state was
    2.33 s at 8, 1.68 at 12, 1.67 at 16 and 1.65 at 24 (one process each).
    16 was measured too, and rejected: compiled immediately, where each
    entry the cache adds recompiles the root at once, Larceny's `base`
    section took more than its 120 s (75 s with 8, 87 with 12).
    Interleaved with `main` (`27b7dd9`) and with the
    argument-array loop alone (above), 3 processes each, 5 iterations at
    the report's counts, load 4.5 to 9.3; the steady state (best of the
    later iterations, median of the processes), the first iteration in
    parentheses:

    | | `main` | the loop alone | both |
    |---|---:|---:|---:|
    | `graphs`, JIT | 2.15 (2.51) s | 2.30 (2.67) | **1.67** (2.06) |
    | `graphs`, native | 3.14 (3.18) s | 3.33 (3.40) | **1.72** (1.89) |
    | `scheme`, JIT | 0.404 (0.95) s | 0.405 (0.99) | **0.371** (0.95) |
    | `scheme`, native | 0.509 (1.19) s | 0.519 (1.22) | **0.478** (1.02) |
    | `compiler`, `dynamic`, `peval`, `conform`, `mazefun`, `deriv` | | | within the runs' spread of `main`'s, JIT and native |

    With a cache of 16, `graphs`' compilations took 3.9 s of the
    compiler threads' time instead of 3.1 (one traced process each).
- **No uncached interpreter (M8-04).** *Rejected:* the Bytecode DSL's uncached
  tier (`enableUncachedInterpreter`), which runs a root without allocating the
  cached tier's nodes or quickening until it has been entered or looped 16 times.
  Every operation can run uncached (a call through `IndirectCallNode.getUncached()`,
  a primitive in place with its root's own node, tail calls in a loop of uncached
  calls), so it was measured both ways. With every root uncached at first, the
  prelude's library bodies took 6 ms instead of 11 when a context starts (of
  about 385 ms for `hello.scm`), but splitting broke: a call site in the
  uncached interpreter has no call node, and Truffle decides once, from the call
  nodes a procedure's callers have when it goes polymorphic, whether to split it,
  so `map`'s loop, megamorphic while its callers were still uncached, was never
  split for them (`CallSiteTest`, `StableWarmupTest`, `TailCallCacheTest`). With
  only code that runs once uncached (a program's top level, library bodies, REPL
  inputs, `eval`) and procedures cached from their first call, nothing changed
  measurably: the bodies still took 11 ms, `hello.scm` 386 ms against 385, and
  the interpreter's first runs of 40 benchmarks were within 1-2% (noise).
- **One instruction binds the parameters (M8-04).** A procedure whose
  parameters are all required starts with `BindArguments`: it checks the arity
  and stores each argument in its parameter's local (a `LocalRangeAccessor`),
  boxed if the parameter is assigned, through the local's boxing-elimination
  profile, so a fixnum parameter is an unboxed `long` as with a `StoreLocal`.
  It replaces `CheckArity` and a load and a store per parameter. A rest
  parameter, or more than 31 parameters, keeps those.
- **A loop's jump back stores in place (M9-03).** A self tail call that loops
  (a contified loop's, a fixed letrec* variable's, or a possible one through a
  global, whose procedure is still compared first) evaluates each argument
  straight into its parameter when no later argument refers to or assigns that
  parameter (in lambdas in it too), the parameter isn't boxed, and the argument
  isn't a call; the others go through temporaries, as every argument did
  before. In `(loop (+ i 1) (cons i acc))` only `i` waits; in `(loop (+ j 1)
  (- j 1))` neither does. Each argument still sees the parameters as they
  were. A temporary was a frame slot and a store,
  a load and a clear on every iteration. A boxed parameter keeps its temporary
  so that its fresh box is made once every argument is evaluated: a
  continuation captured in a later argument and resumed twice gives each
  resumption a box of its own, as a `let` does. A call's value doesn't go
  straight in either: it comes from either of two instructions (the call, or
  the resumption of a suspended frame), and the Bytecode DSL never quickens a
  store of such a value, so the parameter's local would turn generic and every
  use of a fixnum parameter boxed (`tak`'s, 4% slower); through the temporary,
  the parameter's store unboxes it. `tests/diff/loop-direct-stores.scm`.
  In the interpreter (Apple M3 Max shared with other work, load 3-15, a fresh
  JVM per run, interleaved with the code before): a micro-benchmark of three
  loops 0.88 times; the report's interpreter subset at its scale (54 programs,
  2 rounds, best of each) 0.97 times: `sum` and `sumfp` 0.67, `puzzle` 0.76,
  `ray` 0.87, `wc` 0.88, the longest programs 0.98, `tak` 1.00, and a few short
  first runs 1.05-1.15 (`diviter`, `mbrot`), whose later iterations are as fast
  or faster: a first run there is the host compiler's (below). With the JIT
  (24 programs, 3 iterations, 2 rounds) the first iteration 1.01 times, the
  steady state 1.00: noise.
- **What else an interpreted call costs (M9-03).** Measured and not kept, in
  the interpreter, against the code before (`fib 32` and 400 runs of `tak 18
  12 6`, 3 interleaved runs, Apple M3 Max):
  - *Calls with their arguments as operands* (`Call1`-`Call4`, no
    `create.variadic` first): `fib` 0.92 times, `tak` 0.96. But an operand is
    read into a Java local of the call's handler, which stays on the stack for
    as long as the call runs, and the interpreter's and C1's frames keep their
    locals alive: a lazy stream's head passed to a tail loop stayed reachable,
    and every `tail-lazy-*` space test ran out of heap. The variadic array is
    the only thing that holds the arguments, and the callee's prologue clears
    it ("Tail calls keep nothing alive", below). The same operations for tail
    calls (`MakeTailCall0`-`4`), whose handler returns at once, are safe:
    `cpstak`'s loop 0.97 times, `tak` 0.99, not worth the instructions (below).
  - *A `TryCatch` at each call site* (the call stores its value in a local of
    the root's; a capture is thrown, as an `AbstractTruffleException` that
    `SchemeError`, an `unwindExceptions` type, doesn't pass for, and the
    handler suspends): `fib` 0.95 times, `tak` 0.93, but a recursion 1,000,000
    deep, which spills, 1.40 times, and a `call/cc` loop 1.04: every frame a
    spill or a capture suspends unwinds by a Java exception instead of a
    return. The capture check stays a return value.
  - *A default local value* (`defaultLocalValue = "null"`, so a frame's tags
    needn't be filled when it is made): 1-2% on `fib`, but compiled code then
    keeps cleared locals (`tail-lazy-*` ran out of heap) and failed to compile
    some roots (a frame materialized).
  - *An operation for a self tail call through a global* (`IsSelf`, comparing
    the cell's value with the running closure, after the arguments, so no
    temporary for the procedure): `tak` 1.04-1.07 times, with the same
    bytecode otherwise.
  - *The host compiler.* A first run at the report's scale is mostly HotSpot
    (with Graal as its JIT) compiling the bytecode interpreter's
    `continueAt` for that program's instructions, and recompiling it when a
    new one is reached ("made not entrant: uncommon trap" a few times a run).
    The handlers of the instructions a program runs are inlined into it, so an
    operation whose handler inlines a call's whole path costs every program
    that runs it: with `Call1`-`Call4`, `pnpoly`'s `continueAt` took 212 ms to
    compile instead of 131, and its first run 1.15 times as long though it
    makes almost no calls. `@HostCompilerDirectives.InliningCutoff` on the call
    path brought it back (152 ms).
- **The interpreter's first runs (M10-02).** What a first interpreted run
  pays for, and the directions measured against it. Unless said otherwise:
  ecraven's programs at the report's interpreter scale (`bench-report
  --scale 0.1`, the interpreter at 0.1 of that, a fresh JVM per run, the
  launcher's options and `-Xmx2g`), 2 interleaved rounds, the medians; the
  54 programs that finish within 60 s, or the 44 of them that take under
  20 s; an Apple M3 Max shared with other agents, no run started at a
  1-minute load above 10. The noise floor: a build whose JVM code is
  identical (#229's, which only adds a native-image interpreter) measured
  0.96-0.98 times by the geometric mean over the 44, single programs
  ±30% and `tak` ±10%.
  - *Where it goes.* HotSpot compiles `continueAt` (with libgraal) once a
    program has run it enough, with the handlers of the instructions it has
    seen inlined. When the program reaches an instruction the profile hadn't
    seen (a new one, or a quickened variant of one it had), the compiled
    code hits an uncommon trap at the dispatch `switch` (JFR's
    `jdk.Deoptimization`: `unreached`, action `reinterpret`), and the method
    runs as C1's profiling code until libgraal has compiled it again. Over
    the first iteration of 12 programs: 2-9 compilations of `continueAt` and
    2-8 traps a program, each compilation 75-245 ms (`browse` 4 of them,
    532 ms in all, in a first iteration of 0.78 s; `dynamic` 6, 1,227 ms, in
    1.58 s). The first iteration is 1.2-3 times the later ones (`browse`
    0.65 s, then 0.40, 0.22). So a first run's cost follows how many times
    `continueAt` is compiled and how large each compilation is.
  - *Kept: a call's path cut from the host's inlining.* `Call.doDirect`,
    `doIndirect` (the stack budget, the first descent's bookkeeping,
    Truffle's call and argument profile, the trampoline), `raiseHere` and the
    typed operations' `generic` path are `@InliningCutoff`s: methods
    compiled on their own, called from `continueAt` (`HostInliningCutoffTest`).
    The host graph of `browse`'s `continueAt` after inlining went from
    4,364-5,286 to 3,737-5,005, each compilation took 8-50% less
    (`deriv` 112 → 76 ms, `parsing`'s largest 159 → 104, `dynamic`'s 242 →
    120, with the call path alone cut), and the 54 programs' first runs 0.94
    times as long (0.935-0.950 in two runs of 2 rounds; `nqueens` 0.71, `compiler`, `conform`, `slatex`,
    `maze` 0.80-0.82). The Java call it adds to each Scheme call is small
    beside the call's own work: `tak`, `fib` and `ack`, whose time is
    calls, within their noise in the report's runs (0.98-1.08), and the
    interpreter's later iterations (`bench-check`'s interpreter cases, 8
    interleaved rounds) `fib` 0.99, `tak` 1.04, `deriv` 0.95.
    With the JIT (24 programs at the report's counts, 3 iterations, 3
    rounds) the first iteration 1.00 times and the steady state 1.00.
    M10-07 can read this as what makes the host stop inlining a handler: a cutoff, a `@TruffleBoundary`, a path dominated by
    `transferToInterpreter`, or a call it can't devirtualize (a
    primitive's `PrimitiveNode.invoke` from `Call.doPrimitive` and
    `MakeTailCall.doPrimitive` is never inlined: *"not direct call:
    polymorphic"*, so `SetPair.invoke`'s cost there is its own compiled
    code's); and that anything that changes which instructions a program
    reaches moves its first run by the cost of a compilation or two.
  - *Measured, not kept.*
    - The AOT cache with JDK 25's method profiles (JEP 515), trained on the
      interpreter. JDK 25's cache holds no compiled code (only adapters and
      stubs, behind diagnostic flags); it holds profiles, which HotSpot
      installs as methods are linked and libgraal compiles from (with a
      cache, `continueAt` was compiled at 197 ms into the run instead of
      310, from the training's profile). Caches made for `//:launcher_runtime`'s jars by
      hand, against none (24 programs, 3 rounds): trained on
      `bazel/aot-training.scm`, as `bazel-bin/scheme`'s is, first runs 1.044
      times (0.57-1.45: a profile that isn't the program's makes the
      compiled code trap, or makes it large); trained with
      `-XX:-AOTRecordTraining` (classes only) 1.004; trained on 15 of the
      programs interpreted, 1.09 on 20 (17 of them not in the training: its
      `continueAt` covered every handler the training had used, 320 ms to
      compile, and slower code). With the
      JIT (18 programs, 3 iterations, 3 rounds) the first two 0.99 and 1.01,
      the steady state 1.00: `bazel-bin/scheme` keeps its cache as it is
      (D17, "The AOT cache"), and the benchmarks' runtime gets none.
    - Graal's speculation, as JVM options (44 programs):
      `-Djdk.graal.RemoveNeverExecutedCode=false` (no trap for an unseen
      instruction, but every method compiled with its cold paths) 1.041;
      `-Djdk.graal.DeoptsToDisableOptimisticOptimization=3` (the same after
      3 traps of a method) 1.033.
    - The JIT's warm-up thread (D17) also in the interpreter, to start
      `continueAt`'s profile early: 1.003 (1.035 by the fastest runs).
    - `boolean` boxing elimination off (truffle-guidance.md): fewer
      quickened variants, so fewer traps (36 against 47 over the 12 programs
      above), but over the 54 alone 0.985 and 0.992 (`tak` 1.11, `nboyer`
      1.06), and with the cutoffs above 0.925 against their 0.94, `tak`,
      `ack`, `fib` and `nboyer` 1.08-1.14: what it gives short programs, the
      longest give back, and those are the ones near the report's 60 s.
    - `storeBytecodeIndexInFrame = false`, where D13 keeps it on: 1.006 and
      1.020 over the 54 (1.025 over the 44): no cost to recover.
    - `enableQuickening = false`: the Bytecode DSL keeps quickening when
      `boxingEliminationTypes` needs it (the same jar).
- **Tail calls keep nothing alive.** A tail call replaces the frame it is made
  from (R7RS §3.5), so nothing of that frame may stay reachable while the call
  runs: not its variables, nor the arguments it was called with. A tail loop
  over a lazily built list (a stream of promises, SRFI 45's traversal) would
  otherwise keep every element it has forced, and run out of heap. What kept
  them, and what doesn't any more (`tests/space/tail-lazy-*`, under a 32 MB
  heap, interpreted, compiled and under both tortures):
  - *The first call's arguments.* A procedure's argument array is its
    caller's: a call site's variadic array, a trampoline's or a driver's
    `TailCall`, which their Java frames hold until the procedure returns, and a
    loop (a self tail call's jump, a contified loop) never does. The prologue
    clears each argument once bound (`BindArguments`, `ReleaseArguments`); only
    the closure, argument 0, is read after it, and tools read the parameters'
    locals. Compiled code works on a copy of the array (Truffle's argument type
    profile), so an interpreted call site or trampoline also hands the array
    over in `SchemeContext.callArguments`, and a compiled prologue clears that
    one too if its arguments were copied from it. A call with no arguments
    hands nothing over, and clears what an earlier call left: its array
    holds only the procedure, and a procedure with no parameters has no
    `ReleaseArguments` to take it back, so the array kept a thunk, and the
    stream it closed over, while compiled code ran (SRFI 45's leak test 7,
    compiled at once, M15-05). Only the prologue at the
    root of a compilation does (`CompilerDirectives.inCompilationRoot()`): an
    interpreted call enters compiled code there, and a prologue inlined into
    compiled code was called from compiled code. Checking the hand-off in every
    inlined prologue too, a load and a branch on every call that the compiler
    can't remove, made `quicksort` 1.36 times, `triangl` 1.21 times and
    `fibfp` 1.15 times slower than without it (plan.md M9-02). A compiled caller's frame
    keeps nothing it no longer uses, and storing the array from compiled code
    would make it escape where it can otherwise stay virtual (that made `fib`
    2.4 times slower); an interpreted prologue's array is the caller's. A
    control primitive that returns a `TailCall` (`apply`'s list) clears its
    arguments the same way. In the interpreter alone, this costs `fib` about 5%.
  - *The variables of the lets a call is in tail position of.* In
    `(display (let ((h (from 0))) (walk h n)))`, `(walk h n)` is a non-tail call
    of the root but a tail call of the let's body, made from inside the let's
    block: its last operand clears `h` once evaluated (`ThenClear`). Entering a
    contified loop, whose `While` runs inside the blocks of the lets around it,
    clears their variables, and the root's parameters, that the loop's body
    doesn't use. (A jump back to a loop's start leaves the blocks of the lets
    it is in, and the Bytecode DSL clears a block's locals when it is left, so
    an earlier iteration's are gone even if no later one binds them again:
    `tail-lazy-paths`.) A cleared variable is gone from the debugger's view of
    the frame, as it is dead.
  - *The frame on-stack replacement started from.* OSR runs a loop in a copy of
    the interpreter's frame, which Truffle keeps, unchanged, until the loop
    ends. The loop's condition, `LoopHead`, clears it on the compiled loop's
    first iteration: the OSR frame's arguments end with it. (OSR runs in the
    frame itself once the frame has been materialized, as torture does.)
  - *What a prompt's driver holds.* A capture's value is taken from it
    (`Capture.takeValue`), and its segment list let go once handed over: a
    suspended frame's stale operand slot may hold the capture. A resumed frame
    gets its value in a `Resumption` that its `Resumed` empties: the driver's
    Java frames and the continuation root's arguments stay on the stack while
    the program goes on.
  - *The trampoline's loop.* The next tail call waits in the frame's auxiliary
    slot ("The trampoline's loop is a Truffle loop", above), which the loop
    clears as it makes the call, and `Trampoline.run` lets go of it once it is
    there.
  - Not covered: an operand already on the operand stack (the procedure of a
    call that runs) stays there until the call returns.

- **An argument profile only compiled code meets can cycle, and the
  compile modes run without argument type speculation (M14-12, M15-10).** Truffle profiles the argument types of a call
  that isn't inlined in its callee (`OptimizedCallTarget.profileArguments`):
  compiled code that passes a type the profile hasn't seen transfers to the
  interpreter, which widens the profile when it makes the call again. In
  `call-with-values` compiled immediately, with `raise-continuable` inlined
  into it and its call of `%with-handlers` not (a recursion through
  `call-with-values` ends the inlining there), that call passed `()` where
  the profile held a pair. HotSpot's compilation log puts the trap at the
  call of `raise-continuable` (`Call.doDirect`, after its `stackUse`
  store): the interpreter made that call again, which ran
  `raise-continuable`'s own compiled code, where `%with-handlers` is
  inlined, so nothing widened the profile, and each compilation of
  `call-with-values` took the same trap until Graal gave up ("Deopt taken
  too many times"; the fuzzer's `compile` mode, seed 1005, program 5930). A
  handler that re-raises in a non-tail position is enough:

  ```scheme
  (define (g i)
    (with-exception-handler
      (lambda (e) e)
      (lambda ()
        (with-exception-handler
          (lambda (e) (let ((r (raise-continuable e))) r))
          (lambda () (raise-continuable i))))))
  (do ((i 0 (+ i 1))) ((= i 40)) (write (g i)) (newline))
  ```

  Checked from compiled code, the argument is `()`; no interpreted call of
  `%with-handlers` happened between the traps, and its profile didn't change;
  a call out of compiled code just before `%with-handlers`' call, when its
  argument isn't a pair, gives the trap a place of its own, and the profile
  widens once and the cycle ends. `engine.ArgumentTypeSpeculation=false` or
  `compiler.InliningRecursionDepth=0` avoid it too. It takes a type first met
  in compiled code: in the JIT, 200,000 iterations of the same procedure
  compile without a failure, the interpreter having seen both types first. Not
  a wrong result: the root stays interpreted after the bailout.
  - *Not worked around in M14-12.* The levers are engine-wide (no argument
    type speculation; no recursive inlining, which made `tak` 1.2 times
    slower, "Continuations" below), or a call out of compiled code before
    every call. Program 5930's batch no longer reached it (6 reruns of its 10
    programs), and it hadn't been reduced to Truffle alone.
  - *The compile modes run without argument type speculation (M15-10)*
    (`engine.ArgumentTypeSpeculation=false`, beside `engine.OSR=false`,
    `engine.ReturnTypeSpeculation=false` and
    `compiler.DeoptCycleDetectionAllowedRepeats=1`). A test reached it: SRFI
    153's `oset-tests.scm` (#419), compiled at once, aborted after 73 of its
    tests every run, Graal giving up on the `(chibi test)` shim's `run-test`,
    at the argument check of a call inlined into it through a trampoline's
    tail call (`OptimizedCallTarget.areArgumentTypesValid`), and still did
    with a deopt allowed one repeat ("A deopt in an inlined level of a
    recursion", below: this trap repeats without end). Without argument type speculation it ran to its
    end, 124 of 131 (the two left out are #419's, waiting on the
    maintainer). It is now reduced to Truffle alone (docs/upstream.md, "An
    argument type only compiled code passes"): two targets that inline each
    other, with recursive inlining off, and one passing the other a type
    first met in compiled code; each compilation of the first takes the same
    trap, as the interpreter's call runs the second's compiled code, where
    the first is inlined and its arguments aren't profiled. What the compile
    modes test, every target's compiled code, doesn't need the speculation;
    the JIT modes keep it, and so do the launchers, where a target is
    compiled after its calls have run in the interpreter, which profiles
    the types first.
  - *Rejected.* Argument type speculation off in the launchers too: it is
    what lets a target's compiled code take its arguments' types for
    granted, and the JIT hasn't reached the cycle (above: the interpreter
    sees the types first). No recursive
    inlining in the compile modes: it would stop them compiling the code
    the JIT runs, and an inlining budget ends inlining the same way. A call
    out of compiled code before every call: a cost on every call.

- **A return-type profile set after its callee's compilation (M14-12).**
  Truffle casts what a non-inlined call returns to the class its target's
  return-type profile recorded, an exact cast, which the target's code keeps
  sound by invalidating the profile when it returns another class. Code
  compiled while the profile is unset never checks it, and a call already
  running in the interpreter can set it afterwards; then a caller compiled
  later takes the target's values for that class (docs/upstream.md, "A
  return-type profile set after its callee's compilation"). It takes a
  target compiled before any of its calls has returned in the interpreter,
  while one of its calls runs in the interpreter: what compiling immediately
  does to a target whose compiled code deoptimizes and then calls it again.
  The fuzzer's compile mode, seed 1003, program 410: a `guard`'s
  `%call-with-prompt`, compiled again inside its own prompt, returned
  `call/cc`'s capture in the interpreter, and a later `guard`'s `()` was
  taken for a capture, an internal error. Reduced:

  ```scheme
  (write (guard (e (#t 'caught))
           (list (guard (x (#t 0)) 0) (call/cc with-exception-handler))))
  (write (guard (e (#t 'raised)) '()))
  ```

  - *The compile modes run without return-type speculation*
    (`engine.ReturnTypeSpeculation=false`, beside `engine.OSR=false`:
    `bazel/junit.bzl`, tests/driver's `Launch.COMPILE_VM_ARGS`,
    tests/harness's `COMPILE_VM_ARGS`). What they test, every target's
    compiled code, doesn't need it; the JIT modes keep it.
  - *The JIT and the native launcher keep it.* A target is compiled there
    after hundreds of calls, of which those that returned in the interpreter
    set its profile first, and a first descent isn't compiled (M9-01, "Continuations").
    A temporary check at every call site, comparing what compiled code's
    `instanceof` tests on the call's value say with its class, found no
    disagreement over 40 of ecraven's programs in the JIT, nor compiled
    immediately (where profiles out of date were in every program, at
    calls whose callee was inlined or whose caller was compiled before the
    profile was set); only in the fuzzer's program. Natively, installing a
    target's code initializes an unset profile to an invalid one
    (`SubstrateOptimizedCallTarget.onCodeInstalled`), and the fuzzer's
    program runs compiled immediately there.
  - *Rejected.* Return-type speculation off in the launchers too: an
    experimental option, which an embedder would have to set as well, for a
    bug the JIT doesn't reach, and it is what folds a call site's capture
    check (M0-03). A target that declines its
    compilation until one of its calls has returned in the interpreter
    (`prepareForCompilation`, as for first descents): a procedure's
    continuation roots have profiles of their own but share its
    `prepareForCompilation`, so they would still be compiled unset, and
    every kind of root (prompts, primitives, escapes) would need the
    bookkeeping.

- **A deopt in an inlined level of a recursion, compiled at once, is taken
  for a cycle (M15-10).** A procedure that inlines itself and leaves its
  compiled code at an inner level the first time it meets something (a
  branch profile, a specialization) often has no side effect in that level
  before it leaves. The interpreter then goes on from the outer level's
  state before its call (`Call.doDirect`, after its `stackUse` store), and
  makes that call again. The procedure's code is invalid, so
  `CompileImmediately`, compiling synchronously, compiles it again first,
  with the same profiles, into the same graph. Graal's deopt-cycle detection
  (from a target's 15th compilation, `compiler.DeoptCycleDetectionThreshold`)
  fails that compilation for good, as the same deopt in the same graph
  ("Deopt taken too many times"). The compilation would have run, and the
  next level, now the root of its code, would have set the profile in the
  interpreter: one repeat, not a cycle (docs/upstream.md, "A deopt in an
  inlined level of a recursion, with synchronous compilation"). SRFI 116's
  `departures.scm` with `n` at 100,000 failed so 2 runs in 6 on the
  executors (`ifold-right`'s `recur`, compiled 8 to 22 times a run here):
  the trap was the spill check's (`Call.doDirect`'s `checked` profile),
  which a deep recursion meets first at its depth limit, wherever that
  falls. Which level that is depends on the stack: with the threshold at 3,
  an `iappend` of two 100,000-long ilists failed 3 runs in 3 under
  `-Xss256k`; under `-Xss1m`, a `map` over 100,000 records 2 in 3, at the
  spill check, and `(define (count i) (if (= i 100000) 0 (+ 1 (count (+ i
  1)))))` called 5 times 3 in 3, at its base case's branch profile, the
  Bytecode DSL's own.
  - *The compile modes allow a deopt one repeat*
    (`compiler.DeoptCycleDetectionAllowedRepeats=1`, beside `engine.OSR=false`
    and `engine.ReturnTypeSpeculation=false`). A cycle repeats without end,
    so it still fails, at its second repeat; the argument profile above,
    which nothing widens, would. With it, the 3 programs passed 3 runs in 3
    each at a threshold of 3. The JIT and the native launcher don't need
    it: a target is compiled there in the background, after its calls have
    run in the interpreter, which sets the profile first.
  - *The spill check looks at the stack use before the call (M15-59).* One
    repeat wasn't enough for the spill check: SRFI 116's `departures.scm`
    still failed on the executors, 0 runs in 18 on `main`, but 2 in 6 with
    the engine's traces on, and 13 in 20 with M15-59's marks, which change
    nothing the failing procedure does. The traces: `imap-in-order`'s
    `recur` compiled 14 times into the same graph, each left at the spill of
    an inlined level's first call, of `null-ilist?`. The interpreter went on
    from the level outside it, before that level's call of the mapped
    procedure. The check compared the stack use the call would make, and an
    interpreted call adds 2,560 bytes where that compiled one adds 416
    (`StackBudget.callCost`), so that call passed the limit instead: it
    spilled, and set its own site's profile, already set. The profile of
    `null-ilist?`'s call stayed unset, and the next compilation left there
    again: a cycle, a compilation a spill. So the check compares the use
    before the call, which is the same for every call a procedure makes,
    compiled or not: the calls of the level the interpreter goes on from
    pass, and the next level spills at its first call, the one compiled code
    left at. The one call it lets past the limit is within the reserve. It
    adds no compiled code. A base case's branch profile still takes the one
    repeat above.
  - *Rejected.* Setting the check's profiles from compiled code behind a
    boundary, and then leaving it, whose state is then the inner level's
    own: for a repeat (M15-10), because `count`'s base case took the same
    path, and so would any profile met first at an inlined level; for the
    cycle (M15-59), because with a boundary call at every call site, calling a
    closure that adds 1 to its variable allocated 24 bytes a call
    (`TailCallCacheTest`), though it ended the cycle (12 runs in 12). A
    store to a field instead of the boundary: Graal makes a guard of the
    branch and drops the store, and 1 run in 12 still failed. No recursive
    inlining in the compile modes (`compiler.InliningRecursionDepth=0`): it
    would stop them testing the code the JIT runs. A higher threshold: it
    only puts the failure off.

### Continuations: a segmented stack

- `call/cc` returns a `Capture` marker. At each non-tail call site,
  `CallSiteEmitter` emits `CallSite(Call(...), Resumed(SuspendFrame()))`:
  `CallSite` is a value-returning short circuit (`@ShortCircuitOperation`,
  `OR_RETURN_VALUE`) whose converter, `IsValue`, is false only for a
  `Capture`, so the call's value is the site's unless it is a capture; then
  `SuspendFrame`, a custom `@Yield` operation (Truffle 25.1+), runs. It
  `@Bind`s its `ContinuationRootNode` and `MaterializedFrame`, adds
  `Segment(ContinuationRootNode, MaterializedFrame)` to the capture, and
  returns the marker to its own caller, which does the same. The short circuit
  drops the operand it converted, so `IsValue` hands the capture to
  `SuspendFrame` through the context (`SchemeContext.suspending`, set and
  cleared with no Scheme code between). After the call that is five
  instructions (`dup`, `IsValue`, the branch, and on the capture path the yield
  and `Resumed`), with no temporary: M7-02 cut it from ten (a store and loads of
  a local, `IsCapture`, a branch, `SuspendFrame`, `Resumed`, a branch and a
  clear), which were most of the size by which Truffle decides whether to split
  a procedure (the bytecode's length over 6, against `SplittingMaxCalleeSize`,
  100), and work the interpreter did at every call.
- Capture stops at the nearest **prompt** whose tag matches (see D4).
  `call/cc` uses the program's root prompt.
- **Invoking a continuation** resumes segments from the innermost outward, each
  on a fresh Java frame: `resume(copy(frame), value)`. If a capture happens
  during a resume, the segments not yet resumed are added to the new capture.
  Re-entry therefore costs O(1) Java stack depth, and captures share segments
  that are already on the heap.
- **Invoking a full continuation returns; it doesn't throw.** The prelude's
  `%continue` rewinds, then `%apply-continuation` returns an APPLY `Capture`
  (the continuation and its values), which travels up like any capture:
  each frame it passes suspends with nothing kept (`Capture.addSegment` drops
  the frame), every other prompt passes it on as it is, and the root prompt's
  driver replaces its pending segments with the continuation's and resumes
  them. It was an `InvokeContinuation` exception thrown to the root prompt.
  - *Why.* An exception that passes the host-compiled interpreter
    (`continueAt`, with `Call`, the trampoline and `OptimizedDirectCallNode`
    inlined into it) needs the exception edges of the inlined calls, and Graal
    leaves out an edge whose profile says nothing was thrown there. In
    `puzzle`, whose `k` is invoked from inside a `do` loop (so it is a full
    continuation: the loop is a lambda), the throw left through the
    trampoline's Truffle loop (#167), and every throw then deoptimized
    `continueAt` (`not_compiled_exception_handler` at
    `OptimizedDirectCallNode.call`, bci 27, its `handleException`) and it was
    compiled again without the edge, about every 250 ms for as long as the
    program ran (16 times in a 4 s run), although every invoke on the way had
    recorded the exception in its profile by then (`-XX:+PrintMethodData`).
    Before #167 the same deoptimization happened once or twice, and the
    recompiled code kept the edge. Lower host compile thresholds
    (`-XX:CompileThresholdScaling=0.05`) or `-Djdk.graal.UseExceptionProbability=false`
    also end it, but they are the JVM's settings, not ours. Returning keeps
    the transfer on paths the host compiler compiles as taken. In the
    interpreter (medians of 3 interleaved runs, a tenth of the programs'
    counts): `puzzle` 7.5 s → 5.2 s (4.8 s before #167), `maze` 3.6 s →
    3.3 s; the 24 programs of M8-03 and `puzzle` at the report's interpreter
    counts 0.966 times (`puzzle` 0.48, `maze` 0.76, the rest within noise).
    With the JIT nothing changes beyond noise (24 programs, first iteration
    1.004 times, steady state 1.004), except that `puzzle`'s second and third
    iterations at a tenth of its count take about 10% longer (a transient:
    its later iterations, and every iteration at its own count, are as
    before).
  - *Escape-only `k` returns too (M9-04).* Invoking `%call/ec`'s `k` (below)
    returns an ESCAPE `Capture` for its prompt's tag, which travels up the
    same way: the frames it passes are abandoned, the prompt it is for
    returns its value, a driver that holds that prompt flattened into a
    marker drops its pending segments up to it, and every other prompt
    passes it on. It was an `EscapeException` thrown to the prompt. Since
    #173 made `puzzle`'s `return` escape-only, `puzzle` threw it about
    24,000 times at a tenth of its count; a `puzzle` whose `return` is
    reached through two tail calls (so the throw leaves through the
    trampoline's loop, as #172's did) deoptimized `continueAt` 36 times in
    the interpreter (`not_compiled_exception_handler` at
    `OptimizedDirectCallNode.call`, bci 27, in 4 to 5 recompilations), against
    one with the capture. `HostJitPitfallsTest` checks that such a program
    throws nothing. Measured against throwing, on the code after #178
    (which contified `puzzle`'s loop; a fresh JVM per run, interleaved,
    medians, an Apple M3 Max shared with other agents, load 7-12): in the
    interpreter, at a tenth of the counts, `puzzle` 0.93, `quicksort` 0.98,
    `maze` 0.98, `ctak` 0.99, `fibc` 0.97. With the JIT, at a tenth of the
    counts, first iteration and best of the next two: `puzzle` 0.33 and
    1.20, `quicksort` 0.86 and 1.07, `maze` 1.00 and 0.88, `ctak` and `fibc`
    within noise; the 24 programs of M8-03, 1.012 and 0.972 (noise: programs
    that never escape moved as much). At its own count (5 iterations, 3
    runs) `puzzle`'s first iteration is 0.68 times (2.72 s to 1.84 s) and its
    later ones about 1.06 times (best 1.32 s to 1.40 s; `quicksort`'s 1.00):
    a trade-off. Before #178 it was 0.79 and 1.12. It is the compiled shape,
    not the cost of an escape: throwing from compiled code and returning only
    in the interpreter (`CompilerDirectives.inInterpreter`) measured the
    same, and so did returning at once from the driver when the procedure
    it calls escapes to it. `bench-check`: `puzzle` 1.07 times its baseline,
    `quicksort`, `ctak` and `fibc` 0.99-1.01.
  - *With tools, the frames it abandons throw (M12-06).* In bytecode with
    tags, a frame that gets an APPLY or ESCAPE capture at a call site ends
    by throwing it to the prompt, as the Bytecode DSL's unwind exception,
    so that the tools see it end (D13, "Ending an escaped frame for
    tools"). Code without tags, which is what the JIT and the native image
    run, returns as above.
- **Segments are immutable once shared.** Each resume of a segment that a
  continuation can reach copies the frame. This is correct only because of
  assignment conversion (D2): the frame holds no mutable Scheme variables,
  only references to shared boxes. A segment only its prompt driver can
  reach is resumed in place instead (Owned segments, below).
- **Copying a frame:**
  `Truffle.getRuntime().createMaterializedFrame(frame.getArguments(), descriptor)`,
  then `frame.copyTo(0, copy, 0, descriptor.getNumberOfSlots())`. This copies
  every frame slot, operand stack included. It's the copy
  `BytecodeFrame.copy()` makes internally, but `BytecodeFrame` doesn't
  expose its frame, so it can't be used directly. The arguments array is
  shared, not copied (M13-09): a frame suspends only after its prologue,
  which leaves nothing in it but the closure (`BindArguments`,
  `ReleaseArguments`), and nothing writes it after. Every call has an array
  of its own, so the array is the frame's identity, which a copy keeps:
  tools match a resumed copy with the frame that yielded by it (D13,
  "Ending a guard's frames for tools"). The copy is passed to the
  segment's `ContinuationRootNode` call target as `(copy, value)`, through a
  `DirectCallNode` inline cache keyed on the `ContinuationRootNode`.
- **Never resume a shared original frame.** Truffle documents a
  `ContinuationResult` as resumable only once. In M0-02, resuming an original
  frame a second time crashed with `FrameSlotTypeException`. A frame that a
  continuation can reach is only resumed from fresh copies, and that is what
  makes multi-shot possible.
- **A loop resumed by a continuation deoptimizes once, at its first exit
  (M11-04).** A procedure whose loop captures on every iteration (a `call/cc`
  in the loop, or any non-tail call under torture) runs each iteration but
  the first in a continuation root, one per resume. That root is compiled
  after 100 resumes, while the loop's exit is still a branch the bytecode's
  profile has never seen taken, so its compiled code has a
  `transferToInterpreterAndInvalidate` there (the Bytecode DSL's branch
  profile with a zero count), and the loop's one exit takes it. The root's
  return-type profile, which had only seen the `ContinuationResult` of a frame
  that suspends again, changes at the same exit (`Profiled Return Type`).
  Both are profiles that stabilize once: the branch profile is the bytecode
  node's, which the procedure and its continuation roots share, and the
  recompiled root keeps the exit. A root compiled before the first exit pays
  it once if it is the one that exits; nothing cycles. It is Truffle's
  behavior for any branch compiled before it is taken (an OSR-compiled loop's
  exit is the same), so nothing changed in the runtime;
  `ResumedLoopRecompilationTest` counts the invalidations, one with the exit
  first taken after compilation and none with it taken before, in all four
  modes.
  - *Not `LoopHead.releaseOSRParent`.* `-Xlog:deoptimization=debug` reports
    the trap (`transfer_to_interpreter`, action `reinterpret`, which is
    `InvalidateReprofile`: a `transferToInterpreterAndInvalidate`) at the last
    frame state before the branch, the loop condition's: `releaseOSRParent`
    at its return (bci 57), which is what #213's follow-up took for the cause.
    With `releaseOSRParent`'s body taken out, the same trap is reported at
    `FrameWithoutBoxing.unsafeClear` (bci 43, `LoopTest` clearing its
    operand). With `(go 3 0)` run before `(go 5000 0)` in
    `SplitRecompilationTest`'s program, there is none, and a second
    `(go 5000 0)` after the first has none either. `releaseOSRParent` has
    nothing to release in a continuation root: in compiled code the Bytecode
    DSL (25.5) runs it on a fresh virtual frame and binds operations' frames
    to the materialized one, whose arguments are the procedure's own.
    `--engine.TraceTransferToInterpreter` shows only the first
    `transferToInterpreter` the interpreter runs after the trap (the generated
    `continueAt`'s "bytecode or tier changed" path), and
    `--engine.TraceDeoptimizeFrame` traces frames deoptimized on request, not
    traps, so neither named it.
- **A resumed frame's stack operands (M14-12).** No operand that an
  operation may read unboxed waits on the operand stack across a non-tail
  call that can suspend the frame. With boxing elimination, an operation
  quickened to primitive operands reads them with the tag it quickened their
  producers to write (`FRAMES.expectLong`), and a frame suspended while such
  an operand waits keeps it with the tag it was written with. The Bytecode
  DSL's continuation root reconciles a resumed frame's locals with the
  bytecode's current quickening (`reconcileContinuationLocals`), but copies
  its stack operands as they are (docs/upstream.md, "A resumed frame's stack
  operands keep their old tags"). A frame suspended before the operation was
  quickened, and resumed after, deoptimizes the compiled continuation root,
  and the interpreter, whose operation has nothing to generalize (the value
  fits the specialization it has), leaves the quickening as it was: the root
  is compiled the same way again, every such frame invalidates it, and Graal
  gives up after 16 compilations ("Deopt taken too many times"; the fuzzer's
  `compile` mode, seed 1002, programs 9000 to 9009, failed on it, as
  `CompilationFailureAction=Throw` makes it an error). Not a wrong result:
  in the JIT the root stays interpreted after that.
  - *What the compiler does* (`CodeGenerator.heldOperands`). Only the
    intrinsic operations (M7-03) have a primitive operand before their last:
    arithmetic's, the comparisons' and `eq?`'s first, `vector-set!`'s index.
    When such an operand comes before one with a non-tail call in it (a call
    in a lambda counts: a contified loop's body runs in the frame), the
    operands from it to that one are evaluated into locals, in order, and
    the operation reads them from the locals, which the DSL reconciles: a
    store and a load each. A constant, or a variable that is never assigned,
    needs no local: it is evaluated after the call instead (R7RS §4.1.3
    leaves the order of a call's operands unspecified, and neither has an
    effect or changes in the call). Nothing changes where the operation is
    never quickened: the DSL quickens arithmetic or a comparison only when
    each operand comes from an instruction it can quicken to produce a
    primitive, and a call's value comes from a call site, so `fib`'s
    `(+ (fib (- n 1)) (fib (- n 2)))`, `(* n (fact (- n 1)))` and `mbrot`'s
    `(+ r (* (inexact x) step))` compile as before. `vector-set!` into a
    vector of objects reads its index unboxed wherever its value comes from,
    so `(vector-set! v i (f i))` evaluates `(f i)` into a local first.
  - *Where.* 58 sites in ecraven's set, none in the standard libraries: 49
    `vector-set!`s of a call's value (22 in `scheme`'s interpreter, such as
    `(vector-set! rte 0 (code rte))`; `mbrot`'s `(vector-set! (vector-ref
    matrix x) y (count r i step x y))`; `quicksort`'s fill with `(random
    r)`), and 9 operations whose later operand has a call (`compiler`'s
    arithmetic, `matrix`'s `*`). Each takes one local, 5 take two.
    Measured on one machine (bench/README.md "Thresholds"), `main` and the
    change interleaved, runs whose 1-minute load was 10 or less, over the
    13 programs with sites whose harness runs (not `slatex`'s, either way)
    and `fib` and `tak`: the median steady state's ratio is 0.96 to 1.02 in
    the JIT (geometric mean 0.999) and 0.94 to 1.01 natively (0.992), 3 runs
    each, 8 or 9 for `earley`, `mbrotZ`, `paraffins` and `quicksort`, whose
    first 3 differed most; all within the runs' spread.
  - *Rejected.* Repairing the tags in `PromptDriver` before a resume: the
    tag the bytecode at the resume location expects is the DSL's internal
    state (the quickened instructions), not an API. An operation with only
    an object specialization around the operand: one instruction where a
    local takes two, but the operation is then never quickened, and its
    arithmetic boxes in the interpreter. Boxing elimination off: every
    operation boxes in the interpreter (it is what makes `fib` and `tak`
    fast there). Living with it: each continuation root that meets such
    frames loses its compilation for good.
  - `ResumedOperandRecompilationTest` counts the compilations of the
    continuation roots in each shape (arithmetic, a comparison, an
    operation's value held, `vector-set!`'s index with an operation's value
    and with a call's), at most three each and none failed, in all four
    modes: 16 and a failure each before.
- **Owned segments are resumed in place, once.** The frames a stack-depth
  spill suspends are reachable from nothing but the root prompt's pending
  list until something captures them, and the driver resumes each of them
  once and drops it. Such a segment is resumed from its original frame, with
  no copy: that is the Bytecode DSL's own one-shot resume (its continuation
  root runs on the frame it is given, and suspends that same frame again at
  the next yield), so the frame is never resumed twice from one suspension.
  - *Ownership.* A spill's segments share one owner token, which the root
    prompt's driver stamps with the context's sharing epoch when it takes
    them (`Capture.Segment`). A segment is owned while its stamp is the
    current epoch. Every event that may let a continuation reach a segment
    bumps the epoch, so every segment that exists then becomes shared, for
    good: creating a `Continuation` (`call/cc`, a delimited capture, so
    `guard` and `raise` handlers, generators, and continuations an embedder
    re-enters through interop), and a torture-mode capture (so torture
    checks every resume as before; not under owned torture, below). A segment that a capture re-links from
    an inner prompt's pending list into another (`Capture.addOuter`, the
    flattening of `%call-with-prompt`, `guard` and `%call/ec` prompts) is
    made shared too. Every other segment (from a `call/cc` or delimited
    capture, plain torture, a composable continuation's frames) is shared
    from the start. Tools only read pending frames (M6-04), and an error that unwinds
    through pending frames resumes copies, so neither changes ownership.
  - *Checked by two torture modes*, the constant option `scheme.Torture`
    (D17, "Constant options"). Torture (`-Dpolyglot.scheme.Torture=shared`)
    shares every capture, so every resume is from a copy, checked against
    the original (AGENTS.md rule 3). Owned torture
    (`-Dpolyglot.scheme.Torture=owned`) keeps a torture capture's segments
    owned, as a spill's (the driver claims them, and doesn't bump the epoch),
    so every non-tail call's return resumes frames in place, and whatever a
    continuation then reaches is copied and checked. In both, a segment
    resumed in place that is resumed again, in place or from a copy, is an
    internal error: the sign of a continuation that reached an owned segment.
    Both run the unit tests, every conformance section and the `tests/diff`
    programs. With the epoch bump taken out of `Continuation.capture`, owned
    torture fails 14 targets (conformance chibi 6.10 and Larceny's base, two
    diff programs, ten unit test classes), plain torture none, and the JIT
    and compiled modes only the tests that spill (`OwnedSegmentsTest`,
    `SpillTest`, `SpilledFramesTest`, `tests/spec/cont-deep`).
  - *Why:* a spill of a recursion deeper than the stack (`ack(3,12)`) copies
    nearly every frame once, about 1 KB and 240 ns each (M8-01), and nothing
    can ever see the original again. Resuming in place cut `ack(3,10)` by
    about a third in M8-01's experiment.
  - *Considered:* a `shared` flag on each segment, set on every segment a
    capture can reach (a walk of the pending list at each `call/cc`: O(depth)
    per capture, which `fibc` and generators over a deep recursion would pay
    at every call); a walk that stops at the first shared segment, assuming
    the owned ones are always a prefix of the pending list (false once a
    composable continuation is reinstated, whose shared segments go in front
    of owned ones); and a generation per prompt (prompts nest and flatten,
    so a capture would bump every prompt it crosses). The context-wide epoch
    is O(1) at every capture and every resume, and conservative: a capture
    anywhere makes every existing segment shared, even one it can't reach.
    That costs nothing where the gain is, deep recursion without
    continuations; a program that captures pays the copy as before.
- **Stack-depth spill.** A depth counter forces a capture past a threshold,
  then execution resumes on a fresh stack. Deep non-tail recursion never
  overflows the Java stack.
  - *The threshold is the Java stack the thread has (M8-01).* The counter
    estimates bytes (`StackBudget`): each non-tail call adds its caller's
    frame, 2.5 KB from the interpreter, and from compiled code 128 bytes plus
    32 per slot of the caller's frame (measured: 0.5 to 2.2 KB, and 165 to
    870 bytes). Until a thread needs more, the limit is 50 interpreted calls,
    what fits in a 256 KB stack; the first time a call passes it, the
    thread's remaining stack is measured, and the limit becomes it less an
    eighth or 256 KB, whichever is more. Java can't tell how much stack is
    left, so a probe recurses until it overflows, here and on two threads
    with stacks of known sizes, which give the bytes per probe frame; the
    probes repeat until two rounds agree, since a JIT compiles the probe as
    it runs, and if none do, the smallest any round gave counts (a JIT only
    makes the probe's frames smaller, so with the smaller of the figures for
    a frame measured before and after the depth here, a round
    underestimates). A reference thread can run on a larger stack than it
    asks for: glibc gives a new thread the cached stack of an exited one up
    to 4 times its size, so on CI's Linux executors a 512 KB thread ran on a
    1 MB one, as deep as the larger reference, and no round counted. So a
    frame's figure is also at most the larger reference's size, less the
    256 KB of a thread's own overhead (below), over its depth, which a
    larger stack only makes smaller. Each root prompt takes its thread's limit. On a 2 MB stack
    (macOS's default) about 3,300 compiled calls fit before a spill, instead
    of 50; with a larger `-Xss`, more (the probe looks at no more than 64 MB).
    The `scheme` launcher evaluates on a thread with a 256 MB stack unless
    it is given a stack size (D17, "The evaluation thread").
    The option `scheme.SpillDepth` fixes the old count of nested calls
    instead, for tests of spilled frames.
  - *What the count costs a call (M9-02).* Every non-tail call adds its
    caller's cost to the stack use and compares it with the thread's limit,
    a field and not a constant, then puts the old use back when the call
    returns. That replaced incrementing a count, comparing it with the
    constant 50, and decrementing it. In compiled code it costs a recursion
    that does little else a few percent: `fib` 1.06 times and `fibfp`
    1.04 times the code before M8-01 (`c458546` against `de2f55c`). The
    benchmark is `bench-check`'s: fresh JVMs, the median of the last 10 of
    25 iterations, `-XX:+UseSerialGC -Xmx2g`, 7 interleaved rounds. That is
    all of what `fib` and `fibfp` still lose against M7-03 at M9-02 (`main`
    at `47fc603`: 1.06 and 1.04 times). We accept it for what M8-01 gives: a
    deep recursion runs about 3,300 compiled calls deep before a spill
    instead of 50, thousands of times deeper with the launcher's stack, and
    the limit follows the stack the thread really has. With the launcher's
    evaluation thread (D17), that took `ack` from 37.9 to 2.4 times the
    fastest implementation in the report. Tried without gain: the costs as
    `@CompilationFinal` fields, constants in compiled code, made `fib`
    1.12 times slower again. Taking the cost off the use instead of keeping
    the old use live across the call, or comparing with a constant instead
    of the limit (both unsafe, measured only), were slower or within the
    noise.
  - *A stack size the embedder knows isn't measured.* The probe touches
    what it measures, up to 64 MB, which stays resident (60 MB more peak
    RSS for a small program), and overflowing a 16 to 64 MB stack took 0.3
    to 0.6 s. The option `scheme.StackSize` gives the stack size of the
    thread the context is created on (Truffle creates it on the thread that
    first uses it, or, pre-initialized in a native image, the one that
    builds it): on that thread the limit is what a measurement would give,
    and nothing is measured. That is the size less 256 KB (the VM's guard
    zones and the thread's first frames, 118 KB on HotSpot, and the frames
    below the root prompt), at most 64 MB of it as for a measurement, less
    the same reserve: 56 MB of the launcher's 256 MB. The context records that thread, since the option is per
    context and a stack size per thread: any other thread that enters the
    context is measured as before. The launcher passes the size it created
    its evaluation thread with (D17), and nothing when it evaluates on its
    own thread, whose size it doesn't know (`-Xss`, `--stack-size=default`).
    Where the probe still runs, the deepest frame that can catch the
    `StackOverflowError` does, and the frames above it return normally:
    unwinding the error through millions of compiled probe frames took
    three quarters of the time (a 16 MB stack: 331 to 75 ms).
  - *In a native image, calls also check the stack's real depth.* The costs
    were measured on HotSpot, and they aren't upper bounds in a native
    image: there, code Truffle compiled at its first tier, which inlines no
    call, runs each level of a recursion through `apply` as a compiled frame
    plus the frames of a call between call targets, 530 to 590 bytes where
    the costs count 420 to 450 (read from the stack pointer: 1.27 to 1.32
    times). That is more than the reserve's eighth, so such a recursion,
    reaching the first tier while it runs, overflowed a 64 MB stack (limit
    56 MB, 74 MB used) and the native launcher's 8 MB main thread; on the
    JVM, and natively interpreted only (half what the costs count) or once
    the second tier has inlined the recursion, it fit. A native image can
    read where its stack is (an address `StackValue` gives in a
    `@TruffleBoundary` method), so there each root prompt notes where its
    stack starts, and past half the limit, a call that takes the stack use
    across a multiple of 64 KB also spills if the stack below it is deeper
    than the limit: an `xor` and compare on those calls, and a boundary
    call on one in a hundred or more. Between two checks the stack grows by
    what 64 KB of costs stand for, which the 256 KB reserve covers 4 times
    over, whatever the frames are (compiled at either tier, interpreted,
    OSR, primitives or the trampoline between them). Below half the limit,
    a call only compares with it, as on HotSpot (where the half is the limit
    itself), and the costs would have to undercount by more than 2 times to
    overflow there. Checking from the root prompt on, every 16 KB, made
    `fib` (40 calls deep) 25% slower natively, and checking past a quarter
    of the limit, every 16 KB, made the first `ack(3,12)` 40% slower. On
    HotSpot, Java code can't see its stack's depth; the costs, measured
    there, bound it, and the stress matrix (`//tests:space`,
    `StackBudgetTest`) checks they still do. `//tests:space_native` runs the deep recursions through the native
    launcher on stacks from 256 KB to 256 MB. The limit still counts at most
    64 MB of a stack, natively too (next item).
  - *Natively, the limit doesn't use more of a known stack.* Since a native
    image reads its stack's depth, its limit could be most of a known stack,
    on the real depth (the launcher's 256 MB less a reserve, 224 MB), and the
    costs would only say when to read it. Measured twice (native launcher,
    Apple M3 Max), before and after M9-01, and rejected both times: a frame
    that stays on the Java stack costs a recursion's first run more than one
    that spills, unless the whole recursion fits; only the later runs of a
    recursion that then fits gain. The native launcher mostly runs a program
    once, so the limit stays the costs' 56 MB (about 30 MB of real stack).
    HotSpot has no equivalent of `StackValue` short of a native call, so the
    JVM couldn't do it either.
    - *Before M9-01 (#170):* a recursion's first deep run was compiled while
      it descended, before any call had returned, so the first return
      invalidated the code, and each compiled frame of it still on the stack
      deoptimized when it was returned to (`--engine.TraceCompilation` logs
      an `opt deopt` per frame): 25 to 40 µs a frame, where a spilled frame,
      which resumes into new code, costs about 1 µs. Medians of the
      iterations in one process; the first iteration, then the steady ones:

      | | 56 MB counted (kept) | 224 MB real |
      |---|---:|---:|
      | `ack(3,12)` ×4 | 1.20 s, then 1.16 s; no spill; 92 MB | the same |
      | `divrec`, `primes` (M8-01's counts) | unchanged; no spill | the same |
      | `count` 300,000 deep ×6 | 0.1 to 5.3 s, then 25 to 150 ms; 13, then 2 to 5 spills | 10 s, then 3 ms; no spill |
      | build a list and `map` it, 1,000,000 deep, ×6 | 17.7 s, then 0.26 to 0.57 s; 12 to 19 spills; 1.0 GB | 58 to 60 s, then 0.16 to 0.28 s; 0 to 3 spills; 0.9 to 1.1 GB |
      | `count` 10,000,000 deep ×3 | 15.9 s, then 2.3 to 2.8 s; 65 to 69 spills; 4.3 GB | 72 s, then 3.4 s; 3 to 7 spills; 4.9 GB |

      The list's first iteration, traced: 480,000 deoptimized frames and
      6.3 s of collections (308) with the counted limit, 1,530,000 and
      19.7 s (314) with the real one.
    - *After M9-01:* nothing deoptimizes any more (the list's first
      iteration and the 10M `count`'s run, traced: no `opt deopt` with
      either limit), but every collection scans the whole Java stack, and a
      deep recursion's first run allocates as it descends, so its
      collections run with the stack deep below them. The list's first
      iteration is two thirds collections, and they take longer the deeper
      the stack: 1.1 to 1.5 s with the counted limit, 1.5 to 1.6 s with
      224 MB real, about 0.5 s of the rest either way. The first collection
      in the 300,000-deep `count`'s descent paused 85 to 89 ms instead of 35
      to 37 at the same heap size. Medians of 9 interleaved processes; the
      first iteration, the median of the later ones, the process's wall
      time:

      | | 56 MB counted (kept) | 224 MB real |
      |---|---:|---:|
      | `count` 300,000 deep ×12 | 137 ms, then 34 ms; 0.62 s; 13, 4 to 6, then 1 or 2 spills; 359 MB | 185 ms, then 14 ms; 0.42 s; 1, 0 or 1, then no spill; 448 MB |
      | build a list and `map` it, 1,000,000 deep, ×6 | 1.72 s, then 451 ms; 4.49 s; 86, 17 to 25, then 12 spills; 1.0 GB | 2.10 s, then 215 ms; 3.67 s; 10, 3 or 4, then no spill; 1.0 GB |
      | `count` 10,000,000 deep ×3 | 9.9 s, then 4.0 s; 18.0 s; 435, 66 to 71, then 65 spills; 4.7 GB | 11.0 s, then 4.0 s; 19.1 s; 53, 4 to 6, then 3 spills; 5.3 GB |
      | `ack(3,12)` ×4, `divrec` ×6, `primes` ×5 | 1.14 s, 0.36 s and 0.11 s first; no spill | the same (3 processes) |

      The same 56 MB, but of real depth (the costs count an
      interpreted frame 2.5 KB, which takes 1.37 KB natively, and a compiled
      one about twice what it takes, so a recursion goes about twice as deep
      before it spills), 7 processes each against `main`: first iterations
      1.01 to 1.06 times `main`'s, whole runs 0.80 (`count` 300,000 deep),
      1.02 (the list) and 1.03 times (`count` 10,000,000 deep). A sweep of
      the real limit on the first two: first iterations within 5% of
      `main`'s up to 64 MB, and 1.03 to 1.3 times from 96 MB up. The patch
      is on the branch `experiment/native-real-depth-limit-2`, not merged.
    - *A larger young generation.* A minimum heap of 1 GB starts the
      native launcher's young generation at 384 MB instead of 48, so a
      first run collects about a third as often: with the counted limit,
      the list's first iteration took 0.63 s instead of 1.70, the 10M
      `count`'s 6.1 s instead of 10.7, and the 300,000-deep `count`'s 86 ms
      instead of 133. It isn't the default (D17, "Rejected: a 1 GB minimum
      heap for the native launcher"); a user passes `--vm.Xms1g` to the
      executable for it. These tables are without it, and a deeper limit
      wasn't measured with it.
  - *A first descent isn't compiled (M9-01).* Why a deep recursion's first
    run deoptimized frame by frame: Truffle compiles a procedure once it has
    been called a few hundred times, which a recursion does on its way down,
    before any of its calls has returned. Nothing after the recursive call
    has run then: the base case's branch (the Bytecode DSL's branch profile),
    the operation that takes the call's value (`+`, `cons`: uninitialized
    specializations), the call's return-type profile. The first return
    reaches them in compiled code, which deoptimizes and invalidates it
    (natively the trace's first deoptimization resumes right after the
    prologue's `releaseArguments`, #165's code: that is where the base case's
    frame state is, not the cause, as nothing has a side effect between it
    and the base case's branch; on HotSpot the engine logs an uncommon trap
    and `Profiled Return Type` invalidations), and then each compiled frame
    of it still on the stack deoptimizes as it is returned to: 158,000
    frames of a 300,000-deep `count` natively, 25 to 40 µs each. No profile
    can be initialized ahead: what follows a call is any code. So the code
    isn't compiled until it has seen a return:
    - *A site's first descent.* A non-tail call site (its `Trampoline`)
      records whether a call from it has come back, and until one has, counts
      the interpreted frames waiting in its calls. While 8 or more do, the
      procedure's `prepareForCompilation` declines: Truffle retries on a
      later call, and the descent goes on in the interpreter, whose frames
      don't deoptimize. A value comes back from the base case first, and then
      the code compiles with what follows the call. 8, so that a procedure
      whose first call wraps the whole program (`dynamic-wind`'s,
      `with-exception-handler`'s) still compiles, and so that a recursion
      gets there long before a compilation threshold. Compiled code counts
      nothing: the bookkeeping is the interpreter's, on calls from sites that
      haven't returned, so it costs nothing once they have.
    - *What counts as coming back.* Anything but a spill: a value; another
      capture, whose frames are resumed past the call (in their
      continuations, which share the code) or abandoned (an escape, M9-04); an
      exception. A site whose calls never come back with a value (a
      `call/cc` whose `k` is always invoked, as `fibc`'s) mustn't hold its
      procedure off for good; the price is that a descent that ended in an
      escape leaves the next one unprotected, as before. A spill takes the
      waiting frames off the Java stack, but the descent goes on from the
      frame that spilled, on a fresh one: so a spill of 8 or more holds
      compilation off for up to a second, until the descent is 8 deep again
      (100 ms wasn't enough on a loaded CI executor, with a synchronous
      compilation or a collection in between), or something else comes back
      through the site.
    - *Not on-stack replacement.* A loop at the bottom of a first descent is
      compiled as before: OSR code runs in an interpreted frame and returns
      to it, so it leaves no compiled frame of the procedure on the stack.
      Truffle prepares an OSR compilation's root by preparing the root its
      loop is in, with nothing that tells them apart, so the procedure looks
      for Truffle's `BaseOSRRootNode` on the compiler thread's stack. Without
      that, a 30-million-iteration loop 20 calls deep ran in the interpreter:
      1.4 s instead of 0.14 on the JVM, 2.4 s instead of 0.05 natively.
    - *Measured* (Apple M3 Max shared with other agents, runs with a
      1-minute load above 10 left out; medians; the first iteration in a
      fresh process, and the median of the later ones):

      | 5 processes each | JVM before | JVM after | native before | native after |
      |---|---:|---:|---:|---:|
      | `count` 300,000 deep, first | 2.76 s (1.0-2.9) | 0.40 s (0.39-0.46) | 5.04 s (4.3-5.4) | 0.15 s (0.14-0.16) |
      | then (11 more) | 26 ms | 17 ms | 37 ms | 59 ms |
      | build a list 1,000,000 deep and `map` it, first | 2.59 s (1.2-3.6) | 0.90 s (0.88-1.02) | 8.74 s (3.5-9.8) | 0.87 s (0.81-0.91) |
      | then (5 more) | 139 ms | 137 ms | 343 ms | 261 ms |

      Against `main` after #181 (which made `releaseArguments` return early
      outside a compilation root; the first deoptimization still resumes at
      its end, and 19,902 frames still deoptimized in the test's setting),
      3 processes each at a load of 2 to 5: `count` 1.01 to 0.40 s on the
      JVM, 4.99 to 0.15 s natively; the list 1.39 to 0.90 s, 8.54 to 0.81 s.
      Natively, `count`'s later iterations wait for the second tier, which
      comes later when the first one does: over 40 iterations, both settle at
      10 to 12 ms. With the JIT off, the interpreter alone runs the first
      `count` in 0.3 s on the JVM and 0.12 s natively.

      `DeepRecursionFirstRunTest` counts the deoptimized frames, with the
      compiler at the 100th call: a 20,000-deep recursion deoptimized about
      19,900 of them, and now none. Truffle resubmits the declined compilation
      on each call that finds it not queued: 1,200 (native) to 2,800 (JVM)
      times in a 300,000-deep descent, on the compiler threads.
      Elsewhere nothing changes beyond noise (the report's counts, `-Xmx2g`,
      3 iterations in a fresh process, 3 interleaved rounds): ecraven's `ack`,
      `divrec`, `primes`, `destruc` and `nqueens`, whose recursions are
      shallower or return early, measure 0.985 times `main` first and 0.991
      steady on the JVM, 1.005 and 1.012 natively; M8-03's 24 programs 0.995
      and 1.004 on the JVM.
    - *Rejected: spilling a first descent early instead.* Until a call from
      a site had returned, a compiled call from it counted as a 64th of the
      stack limit, so the descent spilled every 64 compiled frames, and the
      first return found at most 64 on the stack (13 to 44 deoptimized
      frames in the test); the first value through the site deoptimized the
      code. Natively its first runs were a little faster (`count` 0.08 s
      against 0.14 to 0.15; the list 0.65 to 0.68 s against 0.78 to 0.87),
      on the JVM about the same. But a recursion that fits in the stack then
      spills when its first descent is compiled, which `StackBudgetTest`
      forbids (under `CompileImmediately` it spilled 45 times, and once under
      owned torture), and under `CompileImmediately` Graal's deopt-cycle
      detection failed a compilation in `EmbeddingGuideTest` (not looked
      into further).
    - *Rejected: profiles that start "seen".* Every node after the call
      would need one, and only `IsValue`'s branch and the return-type
      profile are this runtime's; the rest are the operations' own
      specializations.
    - *Why the interpreter's `deriv` got faster with it (M10-06).*
      `bench-check`'s `deriv-interpreter` went from 104.2 to 84.5 ms in
      #207's thresholds, and the bisection put it on this change alone
      (107.7 ms at #179, 83.2 at #186), though its bookkeeping only adds
      work to an interpreted call. It is HotSpot's code for the bytecode
      interpreter, not ours. The metric is the median of iterations 3 to 6
      of `deriv`'s count 20,000 in the interpreter, which are bimodal:
      about 0.085 s, or 0.21 s while `continueAt` runs in HotSpot's first
      tier (iteration 4, every time, after an uncommon trap makes the
      compiled `continueAt` not entrant at the end of iteration 3), so the
      median is the fast mode. With the JVM's default 12 host compiler
      threads on 16 cores, which the launcher used until #188, #183's code
      (the commit before) settles at 0.10 to 0.11 s an iteration and stays
      there (12 iterations), and this change's at 0.085 to 0.09 s (6
      interleaved rounds, each commit's own jars): the bisection's result.
      With the launcher's 4 threads since #188, both settle at 0.082 to
      0.087 s (4 interleaved rounds), and so does `main` with this change's
      call-path bookkeeping taken out (4 rounds). (Apple M3 Max, 1-minute
      load 11 to 13 throughout; the differences were the same in every
      round.) The two commits compile
      `continueAt` in the same sequence (the same tiers, the same uncommon
      traps, `-XX:+PrintCompilation`), with the same host inlining
      (`-Djdk.graal.Log=HostInliningPhase`: the trees are the same but for
      the new calls, `inFirstDescent` inlined and `enterDescent` and
      `leaveDescent` cut off), and the methods compiled on their own between
      interpreted calls (`callBoundary`, `profiledPERoot`,
      `executeRootNode`, the root's `execute`) end at the same tiers. So what
      differed was the code HotSpot settled on for the same inlining with
      12 threads, not an inlining decision that could reverse, and with the
      4 threads the thresholds since #207 were measured with, #183's code is
      as fast. Nothing to fix.
  - *Spilling is still per frame.* A frame that doesn't fit is materialized
    when it suspends, and until M8's owned segments was also copied when it
    resumed, about 1 KB allocated and 240 ns per frame (`ack`, M8-01);
    recursion much deeper than the stack pays the materialization for nearly
    every frame. A capture links its segments into the
    list the driver takes as the frames suspend (no array to grow and copy).
    Making the driver's loop a Truffle `LoopNode`, so that the program's root
    prompt (which runs once, so is never compiled) is compiled on the stack,
    gained about 3% on `ack` for compilations of 130 to 240 KB that kept
    being invalidated: not done. That was measured in M8-01, before M9-01
    stopped a first descent's compiled frames from deoptimizing one by one
    (below), which may have been what kept invalidating them; not
    re-measured since.
  - *The driver's loop and the host profile (M9-04).* The root prompt's
    driver loop is a Java loop in a root that runs once, as the trampoline's
    was before #167, so it runs as fast as HotSpot compiles
    `PromptDriver.run`, whose profile every other prompt's driver also makes
    (an escape-only `call/cc` runs one, which returns at once). Checked with
    `-XX:+PrintCompilation`, interpreter and JIT, on a deep recursion's return
    path (1,000,000 frames resumed, before and after 300,000 escape-only
    calls, and with an escape-only `call/cc` in every frame resumed), under
    torture (`fib` with and without one in every call), and on a generator
    of full continuations: HotSpot OSR-compiled the loop every time, with 3
    to 6 recompilations and no skipped compilation, and the later rounds took
    as long as in a run without the escapes. Unlike the trampoline's loop
    (`while (result instanceof TailCall)`, which the warm-up never entered),
    every call enters the driver's loop and most take its back-edges, so no
    profile prunes it. `HostJitPitfallsTest` keeps the check.
  - *Rejected:* catching `StackOverflowError` and spilling then: the error can
    come from anywhere (a specialization half done, class loading), and the
    frames it unwound are gone; and a fixed larger count, which a 256 KB
    stack can't hold in the interpreter.
- **Escape-only fast path (M5-04).** When `EscapeAnalysis` proves that a
  `call/cc`'s `k` is never `set!`, and is only called or passed to a known
  procedure (a literal lambda, a `let`-bound lambda or an internal
  definition, or in an isolated program a once-defined global) whose
  parameter qualifies in turn, the call compiles to `%call/ec`: a prompt with
  a fresh tag.
  - *k in lambdas that are only called.* A reference to `k` inside a nested
    lambda qualifies when that lambda is itself only called in the same way:
    a `do` or named `let` loop (`puzzle`'s and `quicksort`'s `return`, whose
    non-tail call kept the loop from being contified before M9-05), a helper bound by
    `let`, `letrec*` or an internal definition, or a lambda passed to a known
    procedure's parameter that qualifies (`maze`'s `vector-for-each-rev`).
    The analysis decides which values (variables, and lambdas' closures) are
    *contained*, used only in the extent of the call that binds or makes
    them, as one greatest fixed point: a value is contained unless it is used
    other than as a call's operator, a qualifying argument or a `let`'s init,
    or is assigned, or is referred to from inside a lambda (between the
    reference and the variable's own root) that isn't contained. So a lambda
    stored, returned, or passed to `map`, `for-each`, `apply` or any other
    procedure of the prelude keeps every variable it refers to from outside
    a full capture, and so does a helper such a lambda calls.
    Every call of a contained closure happens in the extent of the call that
    made it, so every invocation of `k` happens before `%call/ec` returns.
    It runs after contification (M7-02): a contified loop is code of its
    root, not a closure, and needs no rule.
  - *A `call/cc` receiver is only called (M9-05).* `call/cc` calls its
    receiver once, in its own extent, so a receiver is contained when the
    `call/cc`'s own `k` is: an outer `k` used in a nested `call/cc`'s
    receiver is escape-only, and both calls become `%call/ec`. It is one more
    edge of the same fixed point (the receiver depends on its `k`), so `k`s
    that depend on each other, through a helper both are passed to, are
    decided together. A nested receiver whose `k` escapes keeps the outer `k`
    a full capture too: with a full capture there the receiver still runs in
    the extent, and invoking the outer `k` from it would work (the prompt
    marker), but the rule stays with escapes nested in escapes. No benchmark
    program has the shape (`ctak`'s and `fibc`'s nested receivers use their
    own `k`), so none changes.
  - *What it gains.* `puzzle`, `quicksort` and `maze` now escape (`ctak` and
    `fibc` already did). A fresh JVM per run, interleaved with the code
    before, medians of 3 (Apple M3 Max, shared); interpreter
    (`engine.Compilation=false`) at a tenth of the counts: `puzzle` 0.91,
    `quicksort` 1.03, `maze` 1.11, `ctak` and `fibc` 1.01. JIT, at a tenth of
    the counts, first iteration and best of the next two: `puzzle` 2.20 and
    0.85, `quicksort` 0.98 and 0.98, `maze` 0.93 and 0.87, `ctak` and `fibc`
    1.00. `puzzle` at its own count (1000), 2 runs: first iteration 1.85 to
    2.23 s, then 1.50 to 1.35 s.
  - *`puzzle`'s first iteration pays for compiling more.* A full `call/cc`
    ends Truffle's inlining (the receiver runs from the prompt driver after
    the capture), but `%call/ec`'s root calls the receiver directly, so
    `trial`'s recursion, `trial` → `%call/ec` → receiver → loop → `trial`, is
    inlined: the loop's tier-2 compilation takes 0.73 s (39 targets inlined)
    and `%call/ec`'s 0.54 s, against 0.19 s for the largest before, and they
    finish at the end of the first iteration (no deoptimization loop: 81
    host deoptimizations in the run against 62). `ctak` has the same shape
    and compiles as much (two tier-2 compilations of 0.72 s, 89 and 42
    targets inlined), but they pay for themselves within its first
    iteration.
  - *Not cut at the receiver.* Making `%call/ec`'s calls non-inlinable was
    measured and rejected: every way of doing it moves the cost from
    `puzzle`'s first iteration to `ctak`'s and `fibc`'s steady state.
    Truffle has no per-call-site "don't inline" (`DirectCallNode` can only
    force inlining), so a cut is an `IndirectCallNode` or a
    `@TruffleBoundary`, and an `IndirectCallNode` whose target is a
    partial-evaluation constant is inlined like a direct call (a forwarding
    root that called `%call/ec`'s root that way didn't help `puzzle`). Fresh JVMs,
    interleaved with `main`, medians of 2; first iteration and best of the
    next two, at a tenth of the counts unless said:
    - *The calls the driver makes after the receiver's (what it tail-calls)
      indirect:* this cuts the cycle, since `puzzle`'s receiver tail-calls
      the loop. `puzzle` 0.43 and 0.96 (0.72 and 0.95 at its own count),
      `ctak` 1.01 and 1.12-1.15, `fibc` 0.95 and 1.11 (1.06 and 1.17 at its
      own count); `quicksort` and `maze` unchanged; the 24 programs of
      M8-03, first 0.998 and steady 1.017.
    - *The receiver's call indirect:* `ctak` 1.00 and 1.06, `fibc` 1.04 and
      1.12 at its own count. `puzzle`'s 0.44 and 0.99 (0.74 and 0.98 at its
      own count) isn't a cut: the loop's compilation happened not to inline
      `%call/ec`, but the driver still inlines the loop, and the cycle is
      compiled later, in a 13,000-node compilation of `%call/ec`.
    - *Every call indirect:* `ctak` 1.15 and 1.31, `fibc` 1.01 and 1.28.
      *Only where `%call/ec` is inlined into another compilation*
      (`CompilerDirectives.inCompilationRoot()`): `ctak` 1.41 and 1.66,
      `fibc` 1.10 and 1.67. *A direct call behind a boundary:* `ctak` 1.21
      and 1.35.
    - *One call site in the driver for the hot calls*, so that its cache's
      targets are inlined once rather than at each of the driver's call
      sites: `fibc`'s steady state 1.44 (the receiver's call, out of the
      loop, is specialized to the caller's receiver), `puzzle` unchanged.

    What the cut costs `ctak` is the indirect call, not the lost inlining:
    with `engine.ArgumentTypeSpeculation=false` (one run) its steady state
    is 1.24 s both ways. Truffle's own size-aware limit is global: half its
    inlining budget (`compiler.InliningInliningBudget=6000`) gave `puzzle`
    0.79 and 0.97, `ctak` 0.90 and 0.91, `fibc` 0.97 and 1.10, but a
    geometric mean of 1.055 over the 24 programs' first iteration (`sumfp`
    1.88, `fft` 1.33); no recursive inlining
    (`compiler.InliningRecursionDepth=0`, one run) made `tak` 1.2 times
    slower.
  - *Invoking `k`.* Calling `k` returns an ESCAPE `Capture` for its
    prompt, which travels up like any capture (M9-04, "Invoking a full
    continuation returns", above); a `k` tail-called back to its own prompt
    returns with no capture. An escape across a change of dynamic
    environment goes through the prelude's `%escape`, which rewinds first.
    Captures flatten the prompt into a marker like any other, so `k` works
    from re-entered copies too. `unwindExceptions` isn't needed: guard is
    prompt-based (D4), so there are no guest exception handlers for an
    escape to bypass.
- **Spilled frames in tools (M6-04).** Pending segments are frames waiting
  for a value on the heap: past the spill depth, or in a resumed
  continuation. Only the running segment's frames are on the Java stack, so
  Truffle's stack walks see a few frames and then the prompt. Two mechanisms
  put the others back:
  - *Uncaught errors unwind through them.* When a non-raisable error leaves a
    prompt driver with pending segments, the driver resumes each one, from a
    copy, with the error as its value. The `Resumed` operation, which follows
    every `SuspendFrame`, throws it from the call site. The error leaves
    through each frame's call target, so its guest stack trace has every
    frame, in order, with its call's line. Each frame is called with the next
    one's bytecode as its location, since a trace element's location is the
    node that called the frame inside it. A hidden internal root goes first,
    so the first pending frame gets a location too.
  - *Prompts report them as their asynchronous stack.* A driver keeps its
    pending list in a slot of its root's frame whenever it calls out, and the
    prompt roots override `RootNode.findAsynchronousFrames`. Each element is
    the procedure's root, the segment's frame and its resume location, so a
    debugger shows the name, the line and the variables
    (`SuspendedEvent.getAsynchronousStacks()`). The CPU sampler splices the
    same elements after the prompt in each sample (its `GatherAsyncStackTrace`
    option is on by default; `//tests:tools_cpusampler` checks it on `tests/tools/spillme.scm`). Prompt roots report no instrumentable call node,
    so the debugger lists them: it skips frames whose call node isn't
    instrumented code, and it looks for asynchronous stacks only on frames it
    lists.
  - Both stop after 10,000 pending frames, as a JVM limits trace depth. Tools
    only pay when they ask. On the normal path the costs are the slot write
    (virtual in compiled code) and `Resumed`'s type check on each resume.
  - *The sandbox counts them too.* A driver reports each pending frame as
    an enter and a return of an internal `RootTag` node, so
    `sandbox.MaxStackFrames` counts it (D10, "Sandboxing").
  - *Not done:* making `getStackFrames()` itself include them. Truffle builds
    it from a walk of the Java stack, and the spill exists precisely so that
    those frames aren't there.

> **Spike results (M0, Truffle 25.5): go.**
> - **M0-02 (#7):** a capture across 3 frames, resumed 2 and 3 times from
>   copies (above), gives independent executions. Each result equals a fresh
>   run: no leakage of locals, pending operand-stack values, or block-scoped
>   slots, and the capture comes from inside a nested scope with
>   `enableBlockScoping` on. A `Box` is shared across resumes. This holds both
>   interpreted and compiled. Resuming the original frame twice crashes.
> - **M0-03 (#11):** with call → `IsCapture` → `SuspendFrame` at every call
>   site, `fib(30)` and `tak(24,16,8)` compile to exactly the same IR and
>   machine-code size as plain calls, and run within noise (about 0–2%).
>   Return-type profiling folds `instanceof Capture`, and the `SuspendFrame`
>   branch and the temporary local disappear. That's the best case: call
>   sites whose callees return several types keep one type check per call.

### Dynamic environment

- One immutable record, `DynEnv { winders, parameterization, handlers }`,
  held in a per-context slot. Every continuation captures the current
  `DynEnv`.
- **Every** change of control, whether invoking a continuation, an escape, a
  prompt return, or `exit`, goes through a single `rewind(from, to)`. It runs
  the after-thunks and before-thunks along the path through the common
  ancestor, each in its own dynamic environment. Nothing else is allowed to
  change `DynEnv.winders`.

---

## Decisions

Each entry: the decision, why, and what was rejected.

### D1. Value representation

| Scheme | Java |
|---|---|
| exact integer | `long`; overflows into `SBigInteger` (wrapping `BigInteger`). Results that fit in a `long` are always demoted back, so each value has exactly one representation. |
| exact rational | `SRational` (normalized `BigInteger` numerator and denominator) |
| inexact real | `double` |
| complex | `SComplex { real, imag }`. Both parts are real numbers of the **same exactness**: exact (`long`, `SBigInteger` or `SRational`) or inexact (`double`). Mixing exactness makes both parts inexact. |
| boolean | `boolean` |
| char | `SChar` (`int` code point), with a cache for 0–255 |
| string | `SString`: Latin-1 `byte[]` until a character above 255 is stored, then UTF-32 `int[]`. Indexing and `string-set!` are O(1). Literals carry an immutable flag. `substring`, `string-append` and `string-copy!` copy between strings of one storage with an array copy (M8-04). A string from Java text (a `String`, or a reader's `char[]`) is built in one pass: Latin-1 bytes until the first unit above 255, then code points, each run of units between surrogates copied by a widening loop of its own (#216 and #220, after M10-05; `codePoints().toArray()` and two more passes until then). A decoder that fills the arrays itself hands them over (`ofLatin1`, `ofCodePoints`, M11-06), copied only to leave out unused room. |
| symbol | `SSymbol`, interned per context (held weakly, so a symbol nothing refers to is collected; M8-02), name is a `TruffleString` |
| pair | `SPair`, mutable `car`/`cdr` fields; a literal's pairs are `LiteralPair`s, a final subclass that `set-car!`, `set-cdr!` and `list-set!` refuse (below) |
| vector / bytevector | `SVector` (`long[]` while every element is a fixnum, `double[]` while every element is a flonum, otherwise `Object[]`, generalizing for good on the first store that doesn't fit; M5-06) / `SBytevector` (`byte[]`), each with an immutable flag for literals |
| empty list, unspecified, eof, default object | singletons |
| procedure | `SClosure { RootCallTarget, Object[] captured }` |
| multiple values | a single value is returned as itself; zero or 2+ values are a `MultipleValues` (`Object[]`) |
| record | `SRecord { SRecordType }`, a static object of Truffle's Static Object Model whose fields are its record fields (M7-04) |
| promise | `SPromise { State }`, `State { done, value }`: R7RS §7.3's promise and the state a forced `delay-force` chain shares (D9) |

- `eq?` compares `long`, `double` (as `eqv?` does), `SChar` and `boolean` by
  value and everything else by identity, so boxing never leaks into results: a
  flonum in a local or in a `double[]` vector is unboxed (M5-06, M7-03), and
  boxed anew each time it is read as an object.
- **Full numeric tower.** Exact and inexact integers, rationals, reals and
  complex numbers, with `(scheme complex)` and `(scheme inexact)`.
  - **Canonical forms.** Every arithmetic result is normalized: a big result
    that fits in a `long` is demoted, a rational with denominator 1 becomes an
    integer, and an exact complex with an exact zero imaginary part becomes a
    real. An inexact zero imaginary part stays complex, so
    `(real? -2.5+0.0i)` is `#f` and `(real? -2.5+0i)` is `#t`, as R7RS §6.2.6
    shows.
  - **Exactness.** `exact` on a `double` gives the exactly equal rational (via
    `BigDecimal`), never an approximation.
  - **The reader** handles every R7RS number syntax: radix and exactness
    prefixes, `n/d`, decimals with exponents, `+inf.0` and `+nan.0`,
    rectangular `a+bi`, and polar `r@θ`.
  - **Transcendental functions** on complex numbers follow the branch cuts in
    R7RS §6.2.6; on log's and atan's, the sign of a zero part says which
    side a number is on (below, "Branch cuts' signs of zero").
  - **Transcendental functions are fdlibm's (`StrictMath`)**: `exp`, `log`
    (with one argument and two, the quotient of two logs), `sin`, `cos`,
    `tan`, `asin`, `acos`, `atan` (one and two arguments), `expt` of flonums,
    and the complex paths (`hypot`, `sinh`, `cosh`, `make-polar`), and the
    reader's polar literals, so `1@1` reads as the bits `(make-polar 1 1)`
    returns. So a program writes the same digits on every platform, in both
    launchers and at every tier. `sqrt` of a flonum stays `Math.sqrt`, which
    IEEE 754 defines (correctly rounded everywhere), and `inexact` of an exact number
    is our own integer arithmetic, also correctly rounded (`Arithmetic.flo`).
    R7RS doesn't fix the accuracy of transcendental functions (§6.2.6), so
    this is about quality,
    found by the fuzzer (D19, #230's follow-up: `(exp 1)` was
    `2.7182818284590455` here, one ulp above the nearest flonum).
    Reproducibility first, then accuracy, then speed. Measured on GraalVM
    25.5 (November 2026), a sweep of 260,000 arguments (20,000 per function,
    seeded), its results compared bit for bit, and against correctly rounded
    references (Python's `decimal` at 80 to 260 digits) for all of them:
    - **`Math` is not reproducible.** `java.lang.Math` is free to differ
      from fdlibm by an ulp, and HotSpot and Graal replace it with
      platform-specific code. On x86-64 (a BuildBuddy executor's Xeon,
      HotSpot's Intel LIBM stubs) `exp`, `log`, `pow`, `sin`, `cos` and `tan`
      differed from AArch64's (an Apple M3 Max) in 9.1%, 4.4%, 9.5%, 7.7%,
      7.7% and 2.8% of the sweep's arguments; `(exp 1)` was
      `2.718281828459045` on x86-64 and `2.7182818284590455` on AArch64.
      On AArch64, `sin` and `cos` are a HotSpot stub and the rest fdlibm,
      and the native launcher (D17) doesn't use that stub: its `sin` and
      `cos` differed from the JVM launcher's in 6% of the arguments. Within
      one VM, `Math` was the same in HotSpot's interpreter, C1, C2 and Graal
      as the host compiler, and in our interpreter and compiled code.
    - **`StrictMath` is**: Java specifies its results bit for bit (fdlibm's
      algorithms), and the sweep's were identical on both platforms, at every
      tier, and in both launchers.
    - **Accuracy** (share of the sweep not correctly rounded; never more than
      1 ulp off, 2 for `(log z1 z2)`): fdlibm `exp` 9.2%, `log` 4.4%, `sin`
      2.8%, `cos` 2.9%, `tan` 2.8%, `asin` 5.8%, `acos` 7.5%, `atan` 0.9%,
      `atan` of two arguments 18%, `expt` 9.5%. x86-64's `Math`: `exp` 0.3%,
      `log` 0%, `sin` 0.1%, `cos` 0.2%, `tan` 0.3%, `expt` 0.1% (the rest are
      fdlibm's there too). AArch64's `Math` `sin` and `cos`: 7.7% each. So
      `StrictMath` is a little less accurate than x86-64's intrinsics, and
      more than AArch64's. `(exp 1)` and `(log 3)` are an ulp off with it
      (`NumbersTest`). chibi-scheme's C library is no better on every
      argument: on macOS its `(asin 0.5)`, `(acos 0.5)` and `(tan 1)` are an
      ulp off, and fdlibm's are the nearest.
    - **Speed** (Apple M3 Max, our JVM launcher, 5 interleaved rounds,
      nanoseconds per call in a loop of a million, `Math` → `StrictMath`):
      with the JIT, `sin` 15.5 → 21.5, `cos` 16 → 20.5, `atan` 17 → 19.5,
      `asin` 17 → 19, `exp` 23 → 20.5, `tan` 30 → 27, `atan` of two 20.5 →
      21, against 7 for the loop alone; in the interpreter within 11% (115
      for the loop alone). ecraven's `fft`, `mbrot`, `nucleic`, `fibfp`,
      `pnpoly`, `sum1` and `sumfp` (3 interleaved rounds, 6 iterations, 2
      of them warmup) were within 1% of `Math` once compiled, and within
      noise interpreted (at a count of 1, where programs that call no
      transcendental function moved as much). `nucleic`'s check passes
      with both. `log` and `expt` of flonums were slower, 500 and 1,050 ns,
      not for fdlibm (3 and 26 ns a call in a Java loop) but because
      `Arithmetic.sign` compared a flonum with exact 0 as an exact rational
      (through `BigDecimal`).
      Flonums and fixnums now take their sign directly, and `log` is 16 ns,
      `expt` 51 ns (#238's follow-up; 3 interleaved rounds, `sqrt` 9.4 and
      the loop 7.4 in the same runs). Then (#242's follow-up) `sign` became
      exact numbers' only: it had taken -0.0 and a NaN for zeros, so
      `(expt +nan.0 0.5)` was 0.0 and `(magnitude -0.0)` -0.0. Each caller
      now tests a flonum's cases itself, as R7RS §6.2.4 and IEEE 754 have
      them: a NaN operand gives NaN (`(expt 0. +nan.0)` too; but 1 to any
      power is 1, below), any number
      to a zero power is 1 (also a NaN or a negative base: `(expt -1. 0.)`
      is 1.0, not 1.0+0.0i), magnitude is abs, and max and min take 0.0
      above -0.0 (IEEE 754-2019's maximum and minimum).
    - **`expt` and `magnitude` at infinities** (#243's follow-ups). A real
      base to a real power is IEEE 754's pow (R7RS §6.2.3 recommends IEEE
      754-2008's transcendental functions, "particularly with respect to
      infinities and NaNs") whenever the result is real: a non-negative
      base, or an integer-valued flonum power, an infinite one included
      (every flonum beyond 2^53 is an even integer, so pow's |x|^±∞ is the
      limit; pow(±1, ±∞) is 1 as in IEEE 754-2008, where Java's is NaN).
      `(expt -2. 2.)` is 4.0, not 4.0-9.8e-16i from e^(2 log -2). Only a
      negative base to a finite non-integer power is complex: §6.2.6's
      e^(z2 log z1), with the real z2 multiplying each part of log z1 (C99
      Annex G.5.1's real times complex), so `(expt -inf.0 0.5)` is
      +inf.0+inf.0i, the limit of `(expt -1e308 0.5)`, not
      +nan.0+nan.0i from 0·∞. `(* 0 +inf.0)` stays NaN and `(* 0 1.5)`
      0.0: §6.2.2 lets an exact 0 times an inexact number be exact 0
      ("`(* 0 +inf.0)` may return 0, or +nan.0"), and ours is the inexact
      product, the rule of every other operation, IEEE 754's, and the
      typed `*`'s fast path. An exact base to an exact power stays exact.
      The magnitude of a complex number is `StrictMath.hypot`, the same as
      `log`'s real part takes the log of: no overflow of the squares
      (`(magnitude 1e300+1e300i)` was +inf.0), +inf.0 for an infinite part
      even with a NaN one (IEEE 754's hypot), and closer to the nearest
      flonum than `sqrt(x²+y²)` (not correctly rounded in 13% and 17% of a
      sweep of 200,000 arguments). An exact one is exact if it can be,
      `(magnitude 3+4i)` 5, and otherwise the flonum nearest to the root
      of its exact sum of squares (`sqrt`, below), also beyond the
      flonums' range.
    - **A real and a complex number** (M11-01, #244's follow-ups). `+`,
      `-`, `*` and `/` take the real number with each part of the complex
      one on its own, C99 Annex G.5.1's table: x(u+iv) = xu + i(xv),
      (u+iv)/x = u/x + i(v/x), x + (u+iv) = (x+u) + iv, x − (u+iv) =
      (x−u) + i(−v), (u+iv) − x = (u−x) + iv, and x/(u+iv) =
      x(u−iv)/(u²+v²), the real times the conjugate (Annex G leaves this
      one to complex division; ours drops its terms that would multiply
      the real's 0 imaginary part). The real used to become x + 0i, an
      exact 0 that `flo` made 0.0, so 0·∞ made `(* 2. (make-rectangular
      +inf.0 1.))` +inf.0+nan.0i (chibi-scheme and Annex G: +inf.0+2.0i),
      and 0 + -0.0 made `(+ 1. (make-rectangular 1. -0.))` 2.0+0.0i. Each
      part is now one IEEE 754 operation (or, for x/(u+iv), the same ones
      as before, without the zero terms), so its sign of zero is IEEE
      754-2019's: a product or quotient's is the exclusive or of the
      operands' (§6.3), an exactly zero sum of opposite signs (or difference
      of like ones) is +0 (§6.3, round to nearest), and negation flips it
      (§5.5.1). The audit, case by case, against the value before: `+`
      keeps the complex number's imaginary part, -0.0 included; `-` keeps
      it or negates it, so `(- 1. (make-rectangular 1. 0.))` is
      0.0-0.0i, as Annex G has it (0 − 0.0 was 0.0); `*` gives the
      imaginary part x·v's sign, `(* -2. (make-rectangular 1. 0.))`
      -2.0-0.0i (x·v + 0·u was +0.0 whenever x·v was a zero); `/` by a
      real divides each part, without the square of x, so `(/
      (make-rectangular 1. 2.) 1e200)` is 1.0e-200+2.0e-200i, not 0.0+0.0i,
      and a division by ±0.0 gives signed infinities, not NaN; a real
      divided by a complex number has the conjugate's sign, `(/ 1.
      (make-rectangular 1. 0.))` 1.0-0.0i, as 1/z is conj(z)/|z|².
      R7RS §6.2.4 makes -0.0 "distinct (in the sense of eqv?) from 0.0"
      and doesn't fix these signs, nor this accuracy; Annex G and IEEE
      754 do. Unchanged: an exact real with exact parts stays exact (and
      `(* 0 +inf.0+1.i)`'s real part NaN, #243's rule for an exact 0);
      mixed exactness makes both parts inexact; two complex numbers take
      the textbook formulas, but for a division by a complex number, of a
      real or a complex one (below).
    - **A division by a complex number** (M12-01, #249's follow-up) is C99
      Annex G.5.1's `_Cdivd` (its EXAMPLE 2) when either number is
      inexact (`Arithmetic.quotient`); an exact one stays the exact
      textbook formula. It used to square the divisor's parts, so `(/ 1.
      (make-rectangular +inf.0 1.))` was +nan.0-0.0i, `(/ 1.
      (make-rectangular 1e200 1e200))` 0.0-0.0i, and `(/ (make-rectangular
      1e300 1e300) (make-rectangular 1e300 1e300))` +nan.0+nan.0i
      (chibi-scheme's still are). `_Cdivd` scales the divisor's parts by
      2^-k, k = logb(max(|c|, |d|)), before it squares them, and the
      quotient's parts by 2^-k after, so the squares neither overflow nor
      underflow: those three are now 0.0-0.0i, 5.0e-201-5.0e-201i and
      1.0+0.0i. A power of 2 scales exactly, so an ordinary quotient has the
      textbook formula's bits, as before (`tests/diff`'s quotients match
      chibi-scheme's). Then a NaN+NaN i quotient is recomputed by G.5.1
      paragraph 4's infinity properties, where an infinity is a value with
      an infinite part, even if the other is a NaN (G.3): "if the first
      operand is a nonzero finite number or an infinity and the second
      operand is a zero, then the result of the / operator is an infinity;
      if the first operand is an infinity and the second operand is a
      finite number, then the result ... is an infinity; if the first
      operand is a finite number and the second operand is an infinity,
      then the result ... is a zero". A real dividend keeps M11-01's form,
      the real times the conjugate (1/z is conj(z)/|z|², so `(/ 1.
      (make-rectangular 1. 0.))` is still 1.0-0.0i) in `_Cdivd`'s steps
      without the terms that would multiply its 0 imaginary part, and since
      no such term spreads a NaN from one part to the other, a NaN in
      either part is recomputed (in `_Cdivd`, both). R7RS §6.2.6 fixes
      neither this accuracy nor these values; Annex G does.
      - *The dividend is scaled too* (M13-02, #280's follow-up). `_Cdivd`
        scales the divisor only, so the dividend's products with it could
        overflow, or be subnormal and lose bits that the scaling by 2^-k
        then shows: `(/ (make-rectangular 1e308 1e308) 1.+1.i)` was
        +inf.0+0.0i, and `(/ (make-rectangular 1e-310 1e-310)
        (make-rectangular 3e-310 4e-310))`
        0.28000000000000114-0.04000000000000625i. When the dividend's
        larger part is outside [2^-969, 2^1021), where its products with
        the scaled divisor (parts below 2) could be subnormal or overflow,
        its parts are scaled by 2^-j and the quotient's by 2^j after: below,
        to [1, 2), exactly; above, only down to 2^1020, so that its smaller
        part loses bits only if it is below 2^-1019. Inside the range nothing
        changes, so `(/ (make-rectangular 1e308 0.3) (make-rectangular 1.
        0.))` keeps its 0.3 (scaling the 1e308 to 1 would make the 0.3 a
        subnormal), and an ordinary quotient keeps the textbook formula's
        bits. Those two are now 1.0e+308+0.0i and 0.27999999999999997-0.04i.
      - *Limits.* The textbook formula's roundings and cancellation stay,
        now on full-precision products: the second is an ulp from the
        nearest, 0.28-0.04i, and `(/ (make-rectangular 1e-300 1e-300)
        (make-rectangular 3e-300 4e-300))` is 0.28-0.03999999999999997i, the
        nearest being 0.27999999999999997-0.039999999999999994i.
      - *Rejected:* Smith's algorithm (1962) and Baudin and Smith's (2012),
        which divide by the larger part first and so round differently: they
        change the bits of ordinary quotients (Smith's, of 83% of 100,000
        random ones with parts in [-10, 10]), and with them every value
        that goes through one (`tan`'s), for the extreme cases only.
    - **Branch cuts' signs of zero** (M12-01, #249's follow-up). With a
      signed zero, C99 §7.3.3 lets the sign say which side of a cut a
      number is on: "the sign of zero distinguishes one side of a cut from
      another so the function is continuous ... as the cut is approached
      from either side. For example, for the square root function, which
      has a branch cut along the negative real axis, the top of the cut,
      with imaginary part +0, maps to the positive imaginary axis, and the
      bottom of the cut, with imaginary part −0, maps to the negative
      imaginary axis", and Annex G.6 gives each function conjugate
      symmetry, f(conj z) = conj f(z) (csqrt, clog, cacos, casinh, catanh;
      casin(z) = −i casinh(iz) and catan(z) = −i catanh(iz), both odd).
      R7RS §6.2.6 speaks for log and sqrt, and defines asin, acos and atan
      by formulas through them: log's imaginary part lies "from −π
      (inclusive if -0.0 is distinguished, exclusive otherwise) to π
      (inclusive)" (R5RS had "−π (exclusive)"), but sqrt's result has
      "either a positive real part, or a zero real part and a non-negative
      imaginary part", a sentence unchanged from R5RS, and the chibi suite
      tests `(sqrt -1.0-0.0i)` ⇒ 0.0+1.0i. R7RS is the target, so C99's
      rule applies where R7RS is silent:
      - `log` takes the zero's side: fdlibm's atan2 gives −π below the cut
        and π above (unchanged).
      - `atan` is R7RS's formula through log alone, so it takes the side of
        its argument's zero real part: `(atan (make-rectangular -0. 2.))`
        is −π/2+0.549i (C99's and chibi-scheme's), not π/2+0.549i. Its i·z
        and −i·z, and asin's, are Annex G.5.1's products by an imaginary
        number, part by part, i(x+iy) = −y + ix, not (0+i)(x+iy), whose 0·y
        lost the zero's sign (and made a NaN of an infinite part).
      - `sqrt` gives either side of its cut the positive imaginary axis, as
        R7RS's sentence says: `(sqrt (make-rectangular -4. -0.))` stays
        0.0+2.0i, where C99's csqrt gives 0.0−2.0i. Off the cut, where the
        sentence leaves the sign open, the imaginary part takes z's
        (`StrictMath.copySign`), so `(sqrt (make-rectangular 4. -0.))` is
        2.0−0.0i, as csqrt has it (was 2.0+0.0i).
      - `asin` and `acos` are R7RS's formulas through that sqrt, so on
        their cut, the real axis beyond ±1, either zero gives the real
        number's value: `(asin (make-rectangular 2. 0.))` and
        `(asin (make-rectangular 2. -0.))` are both π/2−1.317i, `(asin 2.)`'s,
        as Common Lisp's cut, "continuous with quadrant IV", has it (R7RS
        follows CLtL there), where C99 gives π/2+1.317i above.
      - Off those cuts, `asin` and `atan` are computed where the real part's
        sign is + and the imaginary part's − (a real argument counts as
        there), and elsewhere by the symmetries
        (`ArithmeticComplex.bySymmetry`), so conjugate symmetry and oddness
        hold bit for bit, the signs of zeros included (`(atan
        (make-rectangular 1. -0.))` is π/4−0.0i, was π/4+0.0i); `acos`'s
        formula (Kahan's, below) is conjugate-symmetric by itself. On the
        real axis off the cuts, a complex number's value is the real
        number's (fdlibm's `asin`, `acos` and `atan`) with the zero's sign,
        as C99's is: `(asin (make-rectangular .5 0.))` is
        0.5235987755982989+0.0i (was ...989−1.1102230246251565e-16i).
    - **Special values of the complex elementary functions** (M13-02,
      #280's follow-up). R7RS §6.2.6 defines `sqrt`, `exp`, `log`, `asin`,
      `acos` and `atan` of complex numbers by formulas and says nothing of
      infinities and NaNs there, and §6.2.3 recommends IEEE 754's
      functions "particularly with respect to infinities and NaNs", so they
      give C99 Annex G.6's special values: csqrt (G.6.4.2), cexp
      (G.6.3.1), clog (G.6.3.2), cacos (G.6.1.1), and casin(z) =
      −i casinh(iz) (G.6.2.2) and catan(z) = −i catanh(iz) (G.6.2.3)
      (`ArithmeticComplex`). The formulas gave NaNs from ∞ − ∞ and 0·∞:
      `(sqrt (make-rectangular -inf.0 1.))` was +nan.0+inf.0i and is
      0.0+inf.0i, `(exp (make-rectangular +inf.0 0.))` was +inf.0+nan.0i
      and is +inf.0+0.0i, `(asin (make-rectangular 1. +inf.0))` was
      +nan.0+nan.0i and is 0.0+inf.0i, and `(atan +i)` is C99's
      −i catanh(−1), 0.0+inf.0i, which R7RS's formula gives too, with
      log 0 = −∞. `log`'s already were G.6's (`hypot` and fdlibm's `atan2`
      have the infinities). A real NaN's `asin` and `acos` are NaN (were
      +nan.0+nan.0i; R7RS §6.2.4). Where G.6 leaves a sign unspecified
      (cexp(−∞+i∞) is ±0±i0, csqrt(−∞+iNaN) NaN±i∞), ours is +. What
      R7RS's text overrides:
      - `sqrt`'s cut, to −∞: "a zero real part and a non-negative imaginary
        part", so `(sqrt (make-rectangular -inf.0 -0.))` is 0.0+inf.0i,
        where csqrt gives 0.0−inf.0i (as for finite numbers, above). The
        sentence is read of the exact root, whose real part is zero only on
        the cut: off it the root's real part is positive, even where it
        rounds to 0.0, as at −∞−1i (0.0−inf.0i, csqrt's) or −1e300−1e-300i.
      - `asin`'s and `acos`'s cuts, to ±∞: the real number's value, from
        either zero (above, CLtL's quadrants), so `(asin +inf.0)` is
        π/2−inf.0i and `(acos +inf.0)` 0.0+inf.0i, where casin and cacos
        give π/2+inf.0i and 0.0−inf.0i above the cut.
    - **Kahan's formulas** (M13-02, #280's follow-up) for the finite
      values of `sqrt`, `asin`, `acos` and `atan` ("Branch Cuts for Complex
      Elementary Functions, or Much Ado About Nothing's Sign Bit", 1987),
      where R7RS's formulas round or cancel. `sqrt` is t = √((|x| + |z|)/2)
      and the other part y/2t, not √((|z| − x)/2), which cancels where
      |y| ≪ x (`(sqrt 1.+1e-10i)` was 1.0+0.0i, now 1.0+5.0e-11i). `asin`
      is arctan(x / Re(√(1−z)·√(1+z))) + i arcsinh(Im(conj(√(1−z))·√(1+z)))
      and `acos` 2 arctan(Re √(1−z) / Re √(1+z)) +
      i arcsinh(Im(conj(√(1+z))·√(1−z))), not the log of a sum and
      π/2 − asin z (`(acos 2.-1.i)`'s real part was 0.5073563032171444, now
      the nearest, ...445; `(asin 1e-10+1e-10i)` was
      9.999999999e-11+1.000000082690371e-10i). `atan` is −i catanh(iz),
      with catanh(z) = ¼ log1p(4x / ((1−x)² + y²)) +
      i ½ arg((1−x)(1+x) − y² + 2iy), not a difference of logs (`(atan
      1.+1e-10i)`'s imaginary part was 5.000000413701855e-11, now 5.0e-11).
      Beyond 2^28, asin's and acos's arcsinh is log 2z (to 2^-58), with
      the log of |z|/2, so the products of roots don't overflow; beyond
      2^500, catanh is 1/z + iπ/2 (Kahan's θ); at x = 1, catanh's real part
      is ¼ log(4 + y²) − ½ log y, where y² could underflow. arcsinh is
      fdlibm's `s_asinh.c` on `StrictMath`'s log and log1p (`StrictMath`
      has none). Measured on a seeded sweep of 80,000 arguments, 4,000 per
      function and set (parts uniform in [−10, 10]; of magnitude 10^±20;
      near 0, 10^-20 to 10^-3; near the cut, an imaginary part of 10^-20
      to 10^-2 beyond it; near the branch points ±1 or ±i), each part
      against the correctly rounded value (mpmath, at 600 bits, or more
      until two precisions agree):
      - *Values changed:* 29% to 93% of the parts, by set and function
        (31% to 59% of the ordinary set's).
      - *Accuracy:* the share not correctly rounded fell in every set, from
        28%–93% to 12%–40% (the ordinary set's: sqrt 34% → 23%, asin
        30% → 24%, acos 29% → 25%, atan 59% → 21%), and the largest error
        from 1.4 ulps (atan near ±i) to 7×10^19 (asin near 0: no digit
        right) before, to 1.5 to 3.4 ulps after. A part got worse in up to
        14% of a set's (acos's ordinary one), by an ulp or two:
        `(asin 2.+1.i)`'s real part was the nearest, 1.0634400235777521,
        and is 1.063440023577752.
      - *Speed* (Apple M3 Max, the JVM launcher with the JIT, 5
        interleaved runs at a 1-minute load of 6.6 to 7.6, nanoseconds per
        call in a loop of a million over 8 complex arguments, the loop
        alone 4): `asin` 106 → 45, `acos` 117 → 49, `atan` 113 → 29, since
        they no longer go through the generic complex arithmetic of R7RS's
        formulas; `sqrt` 17 → 20; `exp` 26 and `log` 24, unchanged.
      - chibi-scheme's are R7RS's formulas, so the share of the sweep's
        values that are the same as its fell (sqrt 88% → 26%, asin
        37% → 8%, acos 44% → 7%, atan 67% → 13%); on atan's cut they now
        agree (`(atan (make-rectangular 0. 2.))`'s imaginary part,
        0.5493061443340549, is the nearest; ours was an ulp below).
      - *Rejected:* keeping R7RS's formulas, whose cancellation loses every
        digit near zero and near the cuts; Hull, Fairgrieve and Tang's
        algorithms (1997; FreeBSD's casin and cacos), more accurate still,
        for a few times the code and an ulp or two.
    - **`sqrt` of an exact non-square** is the flonum nearest to its root,
      one rounding of the exact value, as `inexact` of an exact number is
      (above) and as IEEE 754-2019's squareRoot is of its operand (§5.4.1).
      It was `Math.sqrt(flo(z))`: +inf.0 for a z beyond the flonums' range
      whose root is inside it (`(sqrt (* 2 (expt 10 400)))`, now
      1.414213562373095e+200), 0.0 for a tiny one (now
      1.414213562373095e-200 for `(sqrt (/ 2 (expt 10 400)))`, and a
      subnormal where it is one), and an ulp off now and then from the
      double rounding (`(sqrt 719831/227121)` was 1.7802730894245993, the
      nearest is 1.7802730894245995). It is integer arithmetic
      (`Arithmetic.nearestSqrt`): q = ⌊√(n·4^s/d)⌋ of about 64 bits, and
      (q + ½)/2^s rounded once (`Numbers.nearestDouble`), which rounds as
      the irrational root does since no rounding boundary lies between q
      and q+1. A fixnum up to 2^53, exactly a flonum, keeps `Math.sqrt`.
      Checked against Python's integer square root on 3,000 random big
      integers and ratios of up to 2,300 bits: all the same.
    - **`(expt 1. +nan.0)` is 1.0** (M11-01; #243 had made it +nan.0).
      IEEE 754-2019 §9.2.1: "pow(+1, y) is 1 for any y (even a quiet
      NaN)", as C99 F.9.4.4 has it; Java's `pow` gives NaN for any NaN
      power. R7RS §6.2.4 allows either: "An arithmetic operation where one
      operand is NaN returns NaN, unless the implementation can prove that
      the result would be the same if the NaN were replaced by any
      rational number", and 1^q is 1 for every rational q. §6.2.3
      recommends IEEE 754-2008's transcendental functions "particularly
      with respect to infinities and NaNs", and pow(±1, ±∞) is already 1
      here (#244), so a base of 1 (exact or inexact) to any real power is
      1.0. chibi-scheme agrees (C's `pow`). Not pow(−1, NaN), which IEEE
      leaves NaN, nor a NaN base to a non-zero power.
    - Tests: `NumbersTest` (known values, a sweep against `StrictMath`, the
      sweep interpreted and compiled, what the sign of each special value
      gives, NaN and -0.0 against R7RS and IEEE 754, `expt` of negative
      bases and `magnitude` at infinities, a real and a complex number,
      `sqrt` of exact numbers, a division by a complex number and its
      dividend's scaling, the branch cuts' signs of zero with their
      symmetries on a grid, the complex functions' special values (a
      table) and Kahan's formulas, and polar literals against
      `make-polar`),
      `tests/diff/numbers-transcendental.scm` (values that
      both fdlibm and chibi-scheme round to the nearest),
      `tests/diff/numbers-special-values.scm` (NaN and -0.0 where chibi-scheme
      agrees with R7RS), `tests/diff/numbers-expt-magnitude.scm`,
      `tests/diff/numbers-complex-edges.scm`,
      `tests/diff/numbers-division-branch-cuts.scm` and
      `tests/diff/numbers-complex-special-values.scm`.
    - *Rejected:* `Math` (above); `StrictMath` for `exp` and `log` only,
      which wouldn't have fixed the case found, since fdlibm's `(exp 1)` is
      the one an ulp off, and leaves the rest platform-dependent; a correctly
      rounded library (CORE-MATH, CRlibm), which would be a new dependency
      (AGENTS.md), or a port of one to Java, which is a project of its own.
  - **Dispatch.** Arithmetic operations specialize on `long` and `double` as
    fast paths, with overflow checks on the `long` path. `SBigInteger`,
    `SRational` and `SComplex` go through one generic path marked
    `@TruffleBoundary`, so compiled code stays small for the common cases.
  - **Integer division (M13-06).** `quotient`, `remainder`, `modulo` and
    the `truncate/` and `floor/` families divide big integers with Knuth's
    algorithm D on 64-bit digits (`ArithmeticDivision`), where the JDK's
    `BigInteger.divideAndRemainder` runs it on 32-bit digits
    (`MutableBigInteger.divideKnuth`) below its Burnikel-Ziegler thresholds
    (a divisor of 80 32-bit digits and a quotient of 40). A quarter as many
    steps in the inner loop (multiply and subtract), each a 64×64-bit product
    (`Math.unsignedMultiplyHigh`, a Graal intrinsic); each quotient digit
    estimated by Möller and Granlund's 2/1 division with a reciprocal of the
    divisor's top digit (no 128-bit division), then Knuth's test against the
    second digit and, rarely, an add-back. The digits come from and go back
    to `BigInteger`s through their bytes, linear in the size. No library
    (AGENTS.md "Never").
    - **What divides.** #298 and M12's report had `pi` at 7.5 times the
      fastest in the JIT's steady state, 87% of JFR's samples in
      `java.math` and 67% in the JDK's schoolbook division. Replaying both
      programs' integer arithmetic (one run of the benchmark, digits 50 to
      500): `pi` divides 677 times, 19 of them fixnums and 106 by a one-digit
      2 or 4; the other 552 by divisors of 6 to 104 32-bit digits, 368 of
      them balanced (a product of two numbers of the divisor's size divided
      by it: `(quotient (* x y) one)`), and 24 past the JDK's thresholds
      (divisors of 84 to 104 digits, quotients of 41 to 52); and it takes
      300 `exact-integer-sqrt`s of 11 to 208 digits, whose Karatsuba square
      root (JDK 25's) divides inside `java.math`. `chudnovsky` divides 10
      times, once per number of digits, divisors of 10 to 76 digits and
      quotients of 6 to 52, and takes 10 square roots of 11 to 105 digits.
      In JFR's execution samples on the JVM (1 ms), `pi`'s time was 50% in
      `quotient`'s division and 28% in `exact-integer-sqrt`; `chudnovsky`'s
      24% and 11%, the rest mostly our generic arithmetic (`Arithmetic.real`
      and `apply`, `SBigInteger.normalize`) on its many small products.
    - **Thresholds**, measured (Apple M3 Max, GraalVM 25.6's JIT, a loop of
      `divideAndRemainder` against ours on random operands, a 1-minute load
      of 2.1 to 2.3; ours over the JDK's, by divisor × quotient 32-bit
      digits): 6×6 1.08, 8×8 1.00, 16×16 0.60, 26×26 0.39, 52×52 0.30,
      76×76 0.26; past the JDK's thresholds, where it is subquadratic, 80×80
      0.43, 104×52 0.46, 128×128 0.41, 256×256 0.66, 400×400 0.95, 640×640
      1.34; and small quotients, where the conversions dominate, 8×4 1.80,
      11×5 1.30, 16×4 0.96, 52×2 1.42, 52×8 0.62 (GraalVM 25.5's, at a load
      of 7.6, within 0.1 of these but 8×8 0.91 and 8×4 1.16). So ours takes
      a divisor and a quotient of 8 digits or more, and past the JDK's
      thresholds divisors of up to 256; the JDK divides the rest.
      `NumbersTest` checks the results against `divideAndRemainder` on
      random operands of both signs at and around each threshold, and on
      operands that make the rare steps happen (it fails with the add-back
      left out).
    - **Small methods.** The quotient digit's estimate, the multiply and
      subtract and the add-back are methods of their own, as the JDK's
      `mulsub` and `divadd` are. With the loops in one method (GraalVM
      25.5), the JVM's host compiler first ran them in the bytecode
      interpreter until on-stack replacement, and the add-back's first time
      in compiled code sent the division back there: `pi`'s third and fourth
      iterations took 116 and 107 ms against 22 at the tenth, and its first
      142 to 152 against main's 112 to 129; `chudnovsky`'s steady state was
      1.1 to 1.2 times main's over 10 iterations. Small methods are compiled
      once called often enough.
    - **Measured** on GraalVM 25.6 (interleaved: main `92cac7a`, this
      change, and a second copy of each, A/A; 8 rounds of fresh processes,
      25 iterations each, at the report's counts, `pi` 10 and `chudnovsky`
      100; the median over processes of the first iteration and of the
      median of the last 10; a 1-minute load of 2.3 to 5.2, sampled before
      and after each run, none left out; ms, main and its copy → this change
      and its copy):

      | | `pi` first | `pi` steady | `chudnovsky` first | `chudnovsky` steady |
      |---|--:|--:|--:|--:|
      | JIT | 113, 114 → 112, 113 | 28.5, 28.3 → 18.3, 18.4 | 169, 167 → 167, 169 | 16.3, 16.3 → 14.8, 15.1 |
      | Native | 38.1, 37.8 → 27.9, 28.1 | 31.9, 31.9 → 23.0, 23.0 | 43.4, 43.4 → 41.0, 41.0 | 22.6, 22.7 → 19.8, 19.9 |

      `pi` takes 0.65 times as long in the JIT's steady state and 0.72
      natively, and 0.74 natively in its first run; `chudnovsky` 0.92, 0.88
      and 0.94. The JIT's first runs are unchanged: the interpreter's, until
      Truffle has compiled the program. On GraalVM 25.5 (main `ec70c8d`, 6
      rounds at a load of 3.9 to 9.2) the steady states moved alike: `pi`
      28.9 → 19.0 ms with the JIT and 32.7 → 25.4 natively, `chudnovsky`
      16.4 → 15.2 and 22.9 → 20.6. The square roots are untouched, and now
      the larger part of `pi`: in JFR's samples after the change (25.5), 37%
      in `exact-integer-sqrt` and 33% in the division (of the samples, 14%
      in the multiply and subtract and 11% in the conversions to and from
      digits).
    - *Rejected:* a Newton reciprocal or Burnikel-Ziegler below the JDK's
      thresholds: at these sizes `BigInteger.multiply` is schoolbook too
      (Karatsuba from 80 digits), so a reciprocal costs more than one
      division. Exact division (Jebelean's) for divisors known to divide:
      none of these programs' divisions is exact (rationals' gcd
      normalization would be, in `SRational`, outside the numbers area).
      Zimmermann's Karatsuba square root on this division, in place of the
      JDK's: 0.83 to 1.02 times the JDK's time at `pi`'s sizes up to 104
      digits, 0.57 to 0.73 at 125 to 208 (6 calls each per run); not taken
      here, a follow-up (M17-10's is in place, and faster: below).
  - **Integer square roots (M17-10).** `exact-integer-sqrt`, and `sqrt` of
    an exact number, take the root of an integer of 3 to 2,048 32-bit digits
    by Zimmermann's Karatsuba square root (*Karatsuba Square Root*, INRIA
    RR-3805) on 64-bit digits (`ArithmeticSqrt`): the algorithm the JDK's
    `sqrtAndRemainder` runs too, but the whole recursion works in the
    operand's own array, with M13-06's division, where the JDK's makes new
    numbers of 32-bit digits at every level.
    - **Thresholds**, measured (Apple M3 Max, GraalVM 25.6, medians of 15
      interleaved batches on random operands, a 1-minute load of 6.6 to 8.1
      on the JVM and 5.8 to 8.6 natively; ours over the JDK's time, by the
      operand's 32-bit digits):

      | | 3 | 5 | 8 | 11 | 26 | 52 | 104 | 208 | 512 | 1,024 | 2,048 | 3,000 | 8,192 |
      |---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
      | JIT | 0.69 | 0.58 | 0.58 | 0.45 | 0.50 | 0.43 | 0.39 | 0.34 | 0.41 | 0.61 | 0.93 | 1.34 | 2.15 |
      | Native | 0.56 | 0.59 | 0.52 | 0.47 | 0.51 | 0.47 | 0.45 | 0.44 | 0.47 | 0.63 | 0.87 | 1.21 | 1.84 |

      Up to two digits the JDK's is one `Math.sqrt` and a check; past 2,048
      its division and multiplication are subquadratic and ours are not.
      `NumbersTest` checks root and remainder against `sqrtAndRemainder` on
      random operands at and around each threshold and each 64-bit digit's
      edge, on squares and their neighbours, and on roots of long runs of
      ones, which make the rare steps (a quotient of 2^64, a root one too
      large) happen. The largest takes 0.3 ms, so it needs no poll of its
      own (D17, "Interrupts").
  - **Powers (M17-10).** `expt` of an exact real number to an exact integer
    raises the numerator and the denominator apart, each by
    `BigInteger.pow`'s algorithm (`Arithmetic.pow`): the powers of two of the
    base are shifted, and the rest is squared from the exponent's top bit,
    multiplying by the base alone (not, as before, by ever larger squares).
    It is our loop, not one call to `pow`, so that it polls a safepoint
    between multiplications (D17, "Interrupts", with what it gains), and that
    costs nothing: measured as the square roots were (a load of 6.4 to 6.6 on
    the JVM, 6.4 to 7.9 natively), ours over `pow`'s time is 0.74 to 0.99
    for results of 160 to 16,000 bits, and 0.98 to 1.01 up to 16 million, on
    both. Over the loop before, `(expt 3 10000)` takes 0.66 times as long on
    the JVM and 0.55 natively, `(expt 3 10000000)` 0.55 and 0.52, and a power
    of two is a shift: `(expt 2 1000000)` takes 1 to 3 µs, not 2 ms.
    `NumbersTest` checks it against `pow` on random bases and exponents of
    both signs. Only for a result that fits in a `long` is `pow` faster (6
    to 24 ns against 27 to 79): there the fixnum's power is
    `long` multiplications (`fixnumPower`), when the base's bits times the
    exponent are at most 63.
  - **Generic arithmetic (M17-10).** `chudnovsky`'s steady state, in JFR's
    execution samples (1 ms, the JIT) before: 32% in `expt` (of small
    fixnums: `(expt b 3)`, `(expt -1 b)`), 25% in `*`, 19% in `quotient`, 16%
    in `exact-integer-sqrt`; by the innermost frame, `Arithmetic.apply`,
    `real`, `numerator` and `denominator` were a fifth of it. What was ours:
    `expt`'s general path for a fixnum's fixnum power, now `fixnumPower`;
    and `+`, `-` and `*` of two exact integers going through the tests for
    complex numbers, flonums and rationals (two denominators made and
    compared with one), now the first case `apply` tests. After, `expt` is out
    of the profile's top, and the rest is 34% in `*`, 26% in `quotient` and
    16% in the square root (117 samples, so rough): `BigInteger`'s products
    and our division, on `BigInteger`s made for the fixnums among the
    operands.
  - **Measured (M17-10)**, all of it together (interleaved: main `716a19e`,
    the change, and a second copy of each, A/A; 8 rounds of fresh processes,
    25 iterations each, at the report's counts, `pi` 10 and `chudnovsky` 100;
    the median over processes of the first iteration and of the median of the
    last 10; a 1-minute load of 6.6 to 8.5, none left out; ms, main and its
    copy → the change and its copy):

    | | `pi` first | `pi` steady | `chudnovsky` first | `chudnovsky` steady |
    |---|--:|--:|--:|--:|
    | JIT | 117, 118 → 111, 111 | 19.4, 19.3 → 14.6, 14.8 | 174, 177 → 169, 172 | 15.4, 15.1 → 10.8, 10.7 |
    | Native | 29.2, 28.9 → 23.6, 22.8 | 23.5, 23.4 → 17.8, 17.9 | 43.5, 42.7 → 32.8, 33.1 | 21.1, 21.1 → 11.3, 11.5 |

    `pi` takes 0.76 times as long in the steady state on both, and
    `chudnovsky` 0.70 with the JIT and 0.54 natively; natively the first
    iterations take 0.80 and 0.76. Peak RSS is within 4%.
- **Literal pairs are immutable (M10-07).** R7RS §3.4 (*"literal
  constants ... are immutable ... it is an error to attempt to store a new
  value into a location that is denoted by an immutable object"*) and
  §4.1.2 (*"it is an error to attempt to alter a constant (i.e. the value
  of a literal expression) using a mutation procedure like `set-car!` or
  `string-set!`"*) allow not detecting it; literal strings, vectors and
  bytevectors carry an immutable flag, and the maintainer's decision
  (November 2026) was to catch the pair case too, so that
  `(define (g) '(constant-list))` can't return a list a `set-car!` changed,
  at the cost recorded below, which the maintainer accepted.
  - *The representation.* A literal's pairs are `LiteralPair`s, a `final`
    subclass of `SPair` with no field of its own (the class is the mark).
    `set-car!`, `set-cdr!` and `list-set!` take their fast path only for
    exactly `SPair` (`SPair.isMutable`: one compare of the class, which is
    also the type check) and raise *"set-car!: pair is immutable (a
    literal)"* (D8) on a `LiteralPair`. `car`, `cdr` and `pair?` have a
    specialization for each class (`Intrinsics.Car.doPair` on exactly
    `SPair`, `doLiteral` on `LiteralPair`), and the list primitives' loops
    compare the exact class with each of the two (`SPair.asPair`) rather
    than use `instanceof`, which `SPair`'s subclass would make a load of a
    supertype. Everything else (`equal?`, `eqv?`, printing, `append`'s
    shared last argument) takes a literal's pair as any pair.
  - *What is a literal.* `quote`'s datum at any depth (circular ones too),
    a self-evaluating vector's elements, quasiquote's constant parts
    (§4.2.8: *"Portions that do not need to be rebuilt are always
    literal"*; its folded `list->vector` constants are now immutable
    vectors too), so also a `syntax-rules` template's quoted data and
    `case`'s data; the literals of `eval`'s, `load`'s and `include`'s code
    and of library bodies; the prelude image keeps the class (format 3).
    Not: what `read`, `cons`, `list`, `list-copy` (of a literal too),
    `append`'s copies, `map`, `vector->list` and rest lists make, and
    quasiquote's rebuilt parts. Interop's `car` and `cdr` members (D10) are
    read-only on a literal's pairs. The expander makes them
    (`Syntax.toLiteral`, the copy `Syntax.toDatum` already made of a
    literal's syntax).
  - *Memory: none.* Natively (D17), consing 10 million pairs allocates
    153.41 MB with and without it (`--vm.XX:+PrintGCSummary`); on HotSpot a
    pair is 24 bytes either way.
  - *Speed, measured on `main` at 2fef8c8* (M10-02 done), interleaved: this
    design, `main`, and `main` again as an A/A floor, 5 rounds, the
    benchmarks' JVM options (`-Xmx2g`, serial collector, 4 compiler
    threads), an Apple M3 Max shared with other agents, 1-minute load
    2.6-7.3. Ratios to `main`, the median of the per-round ratios [their
    range], A/A in parentheses:
    - JIT (programs' own counts, 10 iterations; first, then the median of
      the last 5): first 0.953 by the geometric mean (A/A 0.997), steady
      0.993 (1.009); `destruc` 0.969 [0.97-0.97] steady, a `length` loop
      0.849, the `set-car!` micro-benchmark (a mutated list, and a sum over
      a literal and a run-time list) 1.014 [1.00-1.03] (0.998 [0.99-1.00]).
    - Interpreter, later iterations (4 iterations at a reduced count, the
      median of the last 3; `nboyer` at size 4): 0.995 by the geometric
      mean, as the A/A (0.995); but the `set-car!` micro-benchmark 1.057
      (0.993), with each iteration 10 times as long to resolve it.
    - Interpreter, first runs: `paraffins` 1.036 [1.02-1.05] (0.996
      [0.98-1.00]), the rest within the A/A; geometric mean 1.005 (0.989).
      `paraffins` compiles the bytecode interpreter's loop (`continueAt`)
      4-5 times in its first run instead of 3 (310-400 ms against 230), and
      `browse` 4 instead of 2-4 (JFR): `doLiteral` is a branch in the `car`
      and `cdr` handlers that the host's profile of the loop, which every
      site shares, hasn't seen when the loop is first compiled, so the
      first literal to reach a `car` in compiled code traps there
      ("The interpreter's first runs").
    - The native launcher's first runs (3 iterations, the first): 1.002 by
      the geometric mean (0.995), but `destruc` 1.016 [1.01-1.02], `mazefun`
      1.013 [1.01-1.02], `browse` 1.009 [1.00-1.02], where the A/A is 1.000
      [0.98-1.01] or tighter (before M10-02, `destruc` and `nboyer` were
      1.044 and 1.046).
  - *Designs measured against it*, each the same way (its own A/B rounds):
    - One specialization for both classes in `car`, `cdr` and `pair?`,
      `instanceof` in the interpreter and the two exact compares compiled
      (branch `literal-pair-one-specialization`, dc745a4): the
      interpreter as `main` (the same `continueAt` compilations; the
      `set-car!` micro-benchmark 0.996), but the JIT 1.10-1.15 on `browse`
      and 1.08 steady on `paraffins`: compiled, every `car` compares the
      class twice and loses the exact class for the next operation.
    - The same with `instanceof` compiled too: the JIT's `set-car!`
      micro-benchmark 1.06.
    - The same with a per-site speculation, in compiled code only, that the
      site sees exactly `SPair` (66e8dd6, an `Assumption` per site,
      invalidated by compiled code when a literal reaches it): `browse` as
      `main`, but `paraffins` steady 1.76 and the micro-benchmark 1.055.
      A `@CompilationFinal` flag instead looped on deoptimization: the
      Bytecode DSL resumes an operation at its start in the interpreter,
      which never sets the flag, and OSR code isn't invalidated by
      `transferToInterpreterAndInvalidate`.
  - Rejected: **(B) a `final boolean immutable` field on `SPair`** (#169,
    closed): every pair 16 → 24 bytes natively (10 million conses 229.61
    MB instead of 152.92), and `destruc` 3-4% slower in the JIT from the
    check. A weak identity set of literal pairs: a hash lookup in every
    `set-car!`.
  - *Accepted by the maintainer* (plan.md M10-07, 2026-11-18): the JIT is
    neutral or faster and memory unchanged, but the interpreter's
    `set-car!` micro-benchmark is 5.7% slower in its later iterations,
    `paraffins`' first interpreted run 3.6%, and the native launcher's first
    runs of `destruc` and `mazefun` 1-2%, each beyond its A/A floor; none of
    the designs above removes one cost without adding another. Under the
    performance priorities at the top of this document (the JIT and the
    native image first, the interpreter after), the maintainer accepted
    them and merged this design as it is (#245): the JIT is neutral or
    faster, memory is unchanged, and the native first runs' cost is under
    2%.
  - *A cost found after it (M13-07): `peval` in the JIT's steady state.*
    `bench-check`'s `peval` baseline rose 1.10 times over M12; bisected
    over copies of every build since M11's baselines, interleaved with A/A
    pairs, its one step is this design: 1.04 times the build before (92.4
    → 95.9 ms, 8 rounds; an earlier 3 rounds 1.09), the A/A within 0.2%,
    and the native launcher's 1.05 (350.4 → 368.4 ms at the report's
    count, 12 rounds).
    `peval` takes quoted lambda expressions apart and rebuilds them as
    lists made at run time, so the same `car` and `cdr` sites see both
    classes (the prelude's `cadr` and `caddr`, its own `const-expr?`):
    both specializations are compiled (`cadr` 588 → 728 bytes of code),
    return-type profiles see two classes where they saw one (`s!`
    deoptimized 8 times instead of 3), and the larger callees leave less
    of the inlining budget (`alpha` inlines 46 calls instead of 61). M10-07's
    measurements had no program that mixes the two kinds of pair in its
    hot code. The designs measured above don't avoid it: one
    specialization for both classes compares the class twice and loses the
    exact class just as these sites do. Kept as the decision's cost
    (bench/README.md, "What got slower over M12").
- **Records (M7-04)** are static objects (Truffle's Static Object Model):
  their fields are fields of the object itself, so a record is one
  allocation and a field access is a field load. A language has one
  `StaticShape` per number of fields, every field an `Object`, shared by all
  the record types with that many fields (`RecordShapes`); the record's type
  is a field of `SRecord`. On HotSpot a shape is a class the model generates;
  in a native image it is an array-based layout, built at run time without
  reflection configuration. Each evaluation of a `define-record-type` makes
  a new `SRecordType`, and a constructor, predicate, accessors and modifiers
  that are primitives made for that type (`%record-constructor`,
  `%record-accessor`, ...), named by their bindings: their nodes hold the
  type and the fields' properties as constants, so call sites run them in
  place (M5-09), and an accessor compiles to a type check and a field load.
  Interop and the debugger see the fields as read-only members (D10).
- **Representations chosen outside loops (M10-06).** A Java loop that
  partial evaluation inlines into compiled code (a primitive that runs in
  place) tests a value's storage once, before the loop, and has a loop per
  storage, rather than calling an accessor that tests it at every element.
  `SString.compare` (`string<?` and the other comparisons) has a loop for
  each pair of storages. It was a loop of `codePointAt`, which reads
  `latin1`, or else `wide`: Graal's speculative guard movement
  (`SpeculativeGuardMovementPhase`) moved the null check of `wide`, which is
  loop-invariant, out of the loop and so above the storage test, where it
  ran for Latin-1 strings too. The first comparison of two Latin-1 strings
  hit it, a `null_check` trap that invalidated the code (`--engine.TraceCompilation`:
  `Invalidated true`, `Reason uncommon trap`; it isn't a transfer to the
  interpreter, so `TraceTransferToInterpreter` doesn't list it). The
  speculation log that then keeps the guard in the loop belongs to the call
  target (`OptimizedCallTarget.speculationLog`), and a split is a call
  target of its own whose log starts empty. In ecraven's `scheme` at its own
  count, 11 splits of `gen-combination-2`'s lambda, which run `string<?` in
  place for the sort's comparison, and `gen-if`'s lambda, which inlined one,
  each deoptimized once (#205 saw 8 splits at a tenth of the count): 34
  deoptimized frames with their callers' on the stack. With a loop per
  storage, none: 12 invalidations → 0, 34 deoptimized frames → 1, 291
  compilations → 242, and the first iteration 5.03 → 4.83 s (0.96×; later
  iterations 3.97 and 3.93 s → 3.94 and 3.91 s; medians of 6 interleaved
  rounds, 3 iterations in a fresh JVM, `-Xmx2g`, the serial collector, an
  Apple M3 Max at a 1-minute load of 4.6 to 6.4; the first iteration was
  faster in 5 of the 6).
  `SplitRecompilationTest` checks that neither code that inlines a
  comparison nor a split that runs one in place is invalidated.
  M12-12 found the same phase moving a guard that can only fail, the null
  check on a cast's branch for null, out of a trampoline's loop: operations
  test their operand's type rather than cast it (D17, "The native
  launcher's steady state").
  Where the storage is tested in place, as `string-ref`'s `codePointAt`
  does once per call, in a Scheme loop no Java loop can take the test out
  of, a wide string's code points are tested for null where they are read
  (`SString.wideCodePoints`: `codePointAt`, `set` and `compare`), and a
  null, which never happens, is a throw rather than a deoptimization, so
  there is no null check of `wide` to move (M15-03's follow-up). Read as
  `wide[index]`, its null check was moved out of the Scheme loop and above
  the test of `latin1`, where it failed for every Latin-1 string; and it
  failed after every recompilation, not once, because the trapping null
  check it became, of a compressed reference, drops its speculation
  (docs/upstream.md, "A trapping null check of a compressed reference
  drops its speculation"). Compiled at once, a procedure that scanned a
  line with `string-ref` was invalidated by every call until its
  compilation failed ("Deopt taken too many times");
  `StringLoopRecompilationTest` checks that it settles.
  - *How it was found.* `-XX:+UnlockDiagnosticVMOptions -XX:+LogCompilation`
    logs each `<uncommon_trap>` with its reason, its speculation and its
    frame state (here the state after the last call before the guard,
    `OptimizedCallTarget.doInvoke`, since nothing with a side effect is
    between them). `--vm.Djdk.graal.Dump=Truffle:1
    --vm.Djdk.graal.PrintGraph=Disable --vm.Djdk.graal.PrintBackendCFG=true
    --vm.Djdk.graal.TrackNodeSourcePosition=true` writes each Truffle
    compilation's final schedule as text (a `.cfg` file per compilation,
    named with HotSpot's compile id), whose deoptimizing nodes carry their
    reason, speculation and Java source position: the read with the trap's
    speculation was `codePointAt`'s `wide[index]` (through `StringCompare`
    and `MakeTailCall.doPrimitive`), scheduled right after the call that
    returned the string. No IGV is needed. `--engine.TraceDeoptimizeFrame`
    printed nothing.
- *Rejected:* `MutableTruffleString` for strings (no compaction, conversion
  costs on every operation); Java `String` (UTF-16, immutable); inexact-only
  complex numbers (the chibi suite assumes the full tower); complex numbers
  with mixed-exactness parts (adds cases to every operation for almost no
  real use); records as an `Object[]` of fields with accessors that are
  closures over a generic `%record-ref` (two allocations per record, and a
  Truffle call, index unboxing and an array bounds check per access: what
  M7-04 replaced); a shape per record type (a generated class per evaluation
  of a definition, so a definition in a loop or in `eval` makes classes
  without bound; the type check it would save is one field load); promises
  as pairs whose car is a unique tag (what they were until promises got a
  type: `pair?` held for them, and `car` and `set-car!` took them apart);
  promises as a record type of the prelude's (they would write as
  `#<record promise>` and show interop their state as members, for no gain
  in speed over `SPromise`).

### D2. Closures: flat closures with assignment conversion

- The compiler computes each lambda's free variables and copies their values
  into `SClosure.captured`. The array is never written once the closure
  exists, so it is `@CompilationFinal(dimensions = 1)` (M5-10): a closure
  that is a compilation constant has constant captured values. The one
  exception is Fixing Letrec (M5-05, below): `PatchCaptured` writes a slot of
  a closure the same `letrec*` made moments before, and only between making
  the closures of a run of lambda inits and running any other code, so no
  call, no other closure and no compiled code can have read the slot yet.
- **Any variable that is the target of `set!` lives in a heap `Box`.** The
  frame holds the box, never the value. `letrec*` and internal `define`
  variables are boxed when a closure captures them, unless they are *fixed*
  ("Fixing Letrec", Waddell, Sarkar and Dybvig 2005; M5-05,
  `scheme.compiler.Closures`): never assigned, bound to a lambda, and not
  mentioned by any init before the last non-lambda init that precedes their
  own. Then the only closures that can capture a fixed variable before it is
  initialized are the lambdas of the run of lambda inits it ends; the code
  generator patches its value into them right after making its own closure.
  In its own lambda's root, a fixed variable is the running closure (frame
  argument 0), so it takes no captured slot, and a tail call of it is a
  plain loop.
- `((lambda (x ...) body) arg ...)` with as many arguments as parameters,
  which `let`, `or` and `case` expand to, makes no closure (M5-05): its
  variables are locals of the root that runs it, the body runs in that root
  (in tail position if the call was), and a boxed variable gets its box once
  every argument has returned, so re-entering an argument's continuation
  binds a fresh one, as a call would.
- Why: Scheme continuations capture control, not variable values. Every
  re-entry must see the same storage locations. Copying a frame on resume is
  correct only if the frame holds no mutable variables. Flat closures also
  keep frames virtual, so Graal's escape analysis works.
- *Rejected:* `enableMaterializedLocalAccesses`, where closures point at the
  outer frame. It forces outer frames onto the heap, and with frame copying it
  gives **wrong semantics**: a closure would keep writing to the original
  frame after a resume has switched to a copy.
- **The M0 spike must include a `set!`'d variable shared across two resumes.**

### D3. Expander: Java, sets of scopes

- The expander is written in Java and uses sets-of-scopes hygiene (Flatt
  2016). It produces a core AST, which the compiler turns into Bytecode DSL
  builder calls.
- Core forms: `quote`, `lambda`, `if`, `set!`, `define`, `begin`, `letrec*`,
  `define-syntax`, `let-syntax`, `letrec-syntax`, `syntax-rules`,
  `include`, `include-ci`, `cond-expand`, `define-library`, `import`,
  `syntax-error`, `quasiquote` (with `unquote` and `unquote-splicing`), the
  auxiliary syntax `else`, `=>`, `...` and `_` (D7), plus the internal form
  `%prompt` (`scheme.compiler.CoreForm`), and SRFI 139's
  `define-syntax-parameter` and `syntax-parameterize`, SRFI 188's
  `splicing-let-syntax` and `splicing-letrec-syntax`, SRFI 212's `alias`,
  SRFI 206's `define-auxiliary-syntax`, and SRFI 147's `define-syntax`,
  `let-syntax` and `letrec-syntax` (below).
- All other derived syntax comes from the `syntax-rules` definitions in R7RS
  §7.3, placed in the prelude. Exceptions: `guard`, which is a prelude macro
  over the prompt-based `%guard` procedure (D4) rather than §7.3's
  definition, and anything a profile later shows needs a core form.
- Why: Java is fast at startup, has no bootstrapping problem, and agents can
  unit-test it. Sets of scopes is the most robust hygiene model, and it
  extends to `syntax-case` (R7RS-large, Sable) without a rewrite.
- *Rejected:* a self-hosted expander in Scheme (needs bootstrapping, slow
  warm-up); explicit renaming or syntactic closures (harder to get right with
  nested definitions and `define-library`).
- **Syntax parameters (SRFI 139, plan.md M15-54).** `(define-syntax-parameter
  keyword spec)`, wherever `define-syntax` may appear, binds the keyword to
  a *syntax parameter*: a binding of its own kind (`SyntaxParameter`,
  beside `Macro` in `SyntacticEnvironment`) that holds its default
  transformer. A use of a keyword that resolves to one expands as a macro
  use, with the parameter's current transformer, through the same path, so
  its source positions are D13's ("Macros", M14-05). `(syntax-parameterize
  ((keyword spec) ...) body ...)` resolves each keyword, a syntax error
  unless it is bound to a syntax parameter (SRFI 139: *"Each keyword must
  be bound to a syntax parameter"*), evaluates the specs where the form is,
  as `let-syntax` does, and expands its body, a body as `let-syntax`'s is
  (R7RS §4.3.1, D14), with those parameters' current transformers the new
  ones. SRFI 139: *"the binding is not shadowed, but adjusted, and so uses
  of the keyword in the expansion of ⟨body⟩ use the new transformers"*:
  every identifier that resolves to the parameter, those a macro's template
  introduces included (the `abort` its user writes in a `forever` loop's
  body, SRFI 190's `yield`), and no identifier that has the name but
  another binding.
  - *The extent is the body's expansion.* The current transformers are the
    expander's own state for the unit it expands (a map from parameter to
    transformer), not a binding: `syntax-parameterize` pushes a frame on the
    work loop's stack (rule 4) that installs them when its body starts and
    puts the old ones back when the body is done, and every form of the
    body, every macro use in it, is expanded while that frame is on the
    stack (a body's definitions' right-hand sides too: they are frames above
    it). A library imported meanwhile is expanded by an expander of its own,
    and sees the defaults. The persistent bindings never change, so a
    syntax error halfway leaves nothing behind.
  - *Opt-in (D21), under a SRFI primitive's name.* `(r7rs %primitives)`
    exports every core form (D15), and the interaction environment imports
    it, so a core form named `syntax-parameterize` would be there without an
    import. These two are named as D21 names a SRFI's Java primitives,
    `%srfi-139-define-syntax-parameter` and `%srfi-139-syntax-parameterize`
    (`CoreForm`'s name for them, which `(r7rs %primitives)` exports and the
    interaction environment finds by name, as it does `%prompt`), and
    `(srfi 139)`'s `export` renames them; `(srfi 211 syntax-parameter)`
    re-exports 139's. A REPL gets `syntax-parameterize` by importing one of
    them, as a program does. Their errors name them as SRFI 139 does
    (`syntax-parameterize needs bindings and a body`).
    - *Corrected by M15-54's implementation:* this first said that the two
      were exported under their own names and that the interaction
      environment didn't find them by name; it imports `(r7rs %primitives)`,
      so it would have had them all the same.
  - *The prelude image* holds no syntax parameter: none of its libraries
    defines one, and SRFI libraries are never in it (D21); writing one is
    the error writing any binding the image doesn't know is.
  - *Rejected:* `syntax-parameterize` as a `let-syntax` of the keyword: a
    new binding, which only identifiers with the body's scope see, so the
    `abort` a macro's template introduces would keep the default, the very
    thing SRFI 139 exists to avoid. *Rejected:* chibi's way
    (`lib/srfi/139.scm`), setting the keyword's binding to the new macro for
    the body and back after: here the binding is in the persistent
    environment, which other units and the prelude image read, and a syntax
    error in the body would leave it changed.
- **SRFI 188, 212 and 206 (plan.md M15-55)** are core forms too, named as
  SRFI 139's are (`%srfi-188-splicing-let-syntax`,
  `%srfi-188-splicing-letrec-syntax`, `%srfi-212-alias`,
  `%srfi-206-define-auxiliary-syntax`) and renamed by their libraries'
  `export`, so a program or a REPL has them only by importing the SRFI (D21's
  opt-in); their errors name them as their SRFIs do. None is in the prelude
  image: no prelude library uses one, and an auxiliary syntax binding is one
  the image doesn't know, as a syntax parameter is.
- **Splicing binding constructs (SRFI 188).** In an expression,
  `(splicing-let-syntax ((keyword spec) ...) form ...)` is `let-syntax` and
  `splicing-letrec-syntax` is `letrec-syntax`, a body and all (SRFI 188:
  *"Like `let-syntax` ... except that in a definition context, the forms
  ⟨form⟩ ... are spliced into the enclosing definition context (in the same
  way as for `begin`)"*). In a definition context, a body or the top level
  of a program, a library or the interaction environment, it binds its
  keywords with a fresh scope as `let-syntax` does, adds the scope to its
  forms, and splices them where it was, as `begin` does; there it may have no
  form, as `(begin)` may.
  - *A definition among the spliced forms binds its identifier without the
    splicing scope*, as a body's definition drops the use-site scope of the
    macro use that produced it (Flatt 2016): so it is a definition of the
    enclosing body or top level, which the forms after the splicing form
    see, and which a keyword's template refers to (SRFI 188's own test:
    `(let ((x #t)) (splicing-let-syntax ((f (syntax-rules () ((f) x))))
    (define x 3) (f)))` is 3). At the top level it is the unit's own
    definition, not a macro-introduced one (D16), unless a macro introduced
    it. The keywords are visible only to identifiers with the scope: the
    forms, and what their macros introduce.
  - *At the top level the keywords are persistent bindings*
    (`SyntacticEnvironment`, under the unit's top-level scope and the
    splicing scope), not the expansion's local ones: a macro defined among
    the forms that a library exports keeps using them when another unit
    expands it, as it would a library's own `define-syntax` helper. In a
    body they are local, as `let-syntax`'s are.
  - Splicing is iterative, as `begin`'s is: the forms go back on the
    queue of the body's or unit's first pass (rule 4).
  - *Rejected:* making R7RS's `let-syntax` splice, as R6RS's and chibi's do
    (chibi's `(srfi 188)` renames its own): R7RS §4.3.1 makes `let-syntax`'s
    body a body, and SRFI 188's test checks that `let-syntax` doesn't splice.
- **Aliases (SRFI 212).** `(alias identifier1 identifier2)` is a definition,
  wherever `define` may appear. It binds identifier1, with its scopes (less a
  body's use-site and splicing scopes, as any definition's), to the binding
  identifier2 resolves to there, of whatever kind (SRFI 212: *"a variable, the
  location of a pattern variable, a type of syntax, a type of syntax
  parameter, or any other quantity"*): a lexical variable (`Ast.Var`, which
  keeps its own name and source), a global cell, a macro, a syntax parameter,
  a core form, auxiliary syntax. No new location or transformer: bindings
  compare by identity, so the two are then `free-identifier=?` (a
  `syntax-rules` literal matches either), `set!` of either assigns the one
  variable (and is the error assigning an import is), `(alias inject
  unquote)` makes `inject` a quasiquote's `unquote`, and a library exports an
  alias as the binding it names. Binding identifier1 binds no other
  identifier, so `bound-identifier=?` and shadowing are unchanged.
  - *An unbound identifier2* (SRFI 212: "it is an error") resolves as any
    unbound identifier does here, to its unit's global variable of that name
    (D15), so the alias names that variable: a later top-level definition of
    it defines it, a reference before one is the unbound variable error, and
    a library that exports such an alias exports a variable it neither
    defines nor imports, the syntax error D7 makes that.
  - *A later definition that changes identifier2's binding* is a syntax
    error (SRFI 212: *"it is an error for a definition to define an
    identifier whose binding has to be known in order to determine the
    meaning of any preceding definition that belongs to the same group"*),
    as it is cheap to see: when the first pass of a body or unit has found
    all its definitions, each alias's identifier2 is resolved again, and a
    binding other than the one aliased is the error.
- **Auxiliary syntax keywords (SRFI 206).** `(define-auxiliary-syntax
  keyword name)`, and `(define-auxiliary-syntax keyword)` for the keyword's
  own name, is a definition wherever `define-syntax` may appear, which binds
  the keyword to *the auxiliary syntax of the name*: a binding of its own
  kind (`AuxiliarySyntax`, in `SyntacticEnvironment`), one per name per
  context, which the persistent environment makes on first use. So two
  keywords defined so, in any libraries or bodies, are one binding exactly
  when their names are the same (SRFI 206: *"A keyword bound through
  define-auxiliary-syntax has the same binding as another identifier ... if
  and only if the other identifier is also bound through
  define-auxiliary-syntax and with the same name"*), and a program that
  imports two libraries' imports one binding twice, which D7 allows. Used as
  a form, it is a syntax error, as D7's auxiliary syntax is.
  - *R7RS's auxiliary syntax is the auxiliary syntax of its name.* `else`,
    `=>`, `...`, `_`, `unquote` and `unquote-splicing` *"behave as if defined
    through define-auxiliary-syntax with their respective names"*: those
    names' auxiliary syntax is D7's core-form binding, so
    `(define-auxiliary-syntax otherwise else)` is a keyword `cond` takes as
    `else`, and `(define-auxiliary-syntax splice unquote-splicing)` one a
    quasiquote splices with.
  - *Auxiliary syntax is a syntax parameter* (*"In a Scheme supporting
    syntax parameters ..., the auxiliary syntax are syntax parameters"*):
    `syntax-parameterize` takes a keyword bound to auxiliary syntax, R7RS's
    six included, and adjusts its current transformer as a syntax
    parameter's (above), the expander's map keyed by the binding; its
    default is the syntax error. The binding doesn't change (*"its identity
    (as far as free-identifier=? is concerned) does not change"*): a
    quasiquote still takes `unquote` as its own and `cond` its `else`, while
    their other uses expand with the new transformer, which is SRFI 206's
    `` (list `,x ,x) `` example.
  - *`(srfi 206 all)` is no file: `Libraries` resolves it.* An import set
    `(only (srfi 206 all) identifier ...)`, inside any `rename`, `prefix` or
    `except`, binds each identifier to the auxiliary syntax of its name; the
    library named in an import set any other way is a syntax error that says
    so (*"can, in import sets, only be referenced in the form (only (srfi 206
    all) identifier …)"*), and `cond-expand`'s `(library (srfi 206 all))`
    holds. So `Libraries` changes with the expander in M15-55.
  - *`auxiliary-syntax-name`*, which `(srfi 206)` exports too, is SRFI 213's
    property key, and 213 is not applicable here (D21): it is the auxiliary
    syntax of its own name, a binding with nothing to look up.
  - *Rejected:* the repository's "poor man's" `(srfi 206 all)`, a library
    exporting a fixed list of keywords: a name missing from the list is no
    auxiliary syntax, where the SRFI makes every name one. *Rejected:* one
    `AuxiliarySyntax` per name for the whole process: bindings belong to a
    context (D7), and the persistent environment is per context.
- **Custom macro transformers (SRFI 147, plan.md M15-56).** `(srfi 147)`'s
  `define-syntax`, `let-syntax` and `letrec-syntax` are core forms of their
  own, named as SRFI 139's are (`%srfi-147-define-syntax`,
  `%srfi-147-let-syntax`, `%srfi-147-letrec-syntax`) and renamed by its
  `export`; its `syntax-rules` is R7RS's, re-exported. Before a transformer
  spec binds its keyword it is *reduced*: a macro use (a keyword bound to a
  macro, or a syntax parameter's or auxiliary syntax's current transformer)
  is expanded, one step at a time in a loop as a body's head forms are
  (rule 4), until the spec is
  - a `syntax-rules`, which binds a macro, as R7RS's does;
  - a keyword, which binds the keyword to the same binding, of whatever
    kind: a macro, a syntax parameter, a core form (`(define-syntax λ
    lambda)`), auxiliary syntax, as SRFI 212's `alias` binds (SRFI 147:
    *"the keyword bound to the transformer spec essentially becomes an
    alias to the syntactic keyword keyword"*), so `λ` is `lambda` as a
    `syntax-rules` literal too;
  - `(begin definition ... spec)`, whose definitions go where the binding
    construct puts them (below) and whose last spec is reduced in turn
    (*"it is allowed that a transformer spec expands into a sequence
    introduced by the keyword begin of multiple definitions eventually
    followed by a transformer spec"*);
  - `(syntax-error ...)`, that error; anything else is a syntax error
    (*"It is an error if the macro use does not expand into a transformer
    spec"*).
  - *Where the definitions go* is where the sample implementation's
    expansion puts them. `define-syntax`'s go before it, in its body or top
    level, as a `begin` there splices its forms, and the spec's macro uses
    get a use-site scope in a body as the body's own do, which those
    definitions drop. `let-syntax` reduces its specs in a body of their own
    around the form, which its keywords and body are inside (*"the
    expansion of the transformer spec takes place in a scope between the
    outer scope of the binding construct and its inner scope"*): the
    sample's `(let () ...)`. `letrec-syntax` is a body in the scope of its
    bindings (*"in the scope of the bindings of the binding construct"*)
    that defines each keyword in turn, as 147's `define-syntax`, and then
    has its own body as a body: the sample's `(let () (define-syntax keyword
    spec) ... (let () body ...))`, with every keyword first bound to the
    placeholder R7RS's `letrec-syntax` binds, so a spec that uses a later
    keyword is the error "used before its transformer is defined", not that
    keyword's outer binding. A definition may define a variable (SRFI 147's
    test: `(begin (define foo 2) (syntax-rules () ((_) foo)))`): one of the
    body's, or at the top level the unit's (D16: a fresh cell when a macro
    introduced it). Splicing goes back on the queue of the body's or unit's
    first pass, as `begin`'s does (rule 4); the bodies are frames of the
    work loop.
  - *Opt-in (D21).* (scheme base)'s `define-syntax`, `let-syntax` and
    `letrec-syntax` keep R7RS §7.1.5's transformer spec, a `syntax-rules`
    (and, as since M3-02, a keyword bound to a macro), so a program that
    doesn't import `(srfi 147)` is unchanged, its syntax errors too. So the
    two libraries' bindings are not the same, as the SRFI asks of a Scheme
    that *"properly"* supports it, and `features` has no
    `custom-macro-transformers`: code written for 147, as 148's sample and
    tests are, imports `(srfi 147)` in place of (scheme base)'s four, which
    is what the sample's `custom-macro-transformers.scm` does where the
    feature is missing.
  - *Not extended:* SRFI 139's `define-syntax-parameter` and
    `syntax-parameterize`, and 188's splicing forms, which 147 says a
    Scheme *should* extend "mutatis mutandis": they are core forms that
    their own SRFIs' importers get, and extending them would change them for
    programs that never import 147. A task whose SRFI needs it changes that,
    here first.
  - *Rejected:* the sample implementation, `syntax-rules` macros that pass a
    continuation (`(:c k ...)`) through every spec's macro use: a keyword
    spec becomes a macro that rewrites its uses (`(syntax-rules () ((_ .
    args) (lambda . args)))`), not an alias, so `λ` would be no
    `syntax-rules` literal's `lambda` and no keyword outside a form's head,
    and every `syntax-rules` spec, every 148 `em-syntax-rules` among them,
    would cost a chain of expansions before it binds anything.
- **Eager macros (SRFI 148, plan.md M15-56)** are the sample implementation,
  ported (D21): `syntax-rules` macros over 147's forms, in
  `src/srfi/scheme/srfi/148/`, their headers and licence kept. Its library
  imports `(srfi 147)` where the sample includes
  `custom-macro-transformers.scm`, takes the portable `148.identifier.scm`
  (`free-identifier=?` and `bound-identifier=?` as `syntax-rules` tricks)
  where the sample takes chibi's `er-macro-transformer` for chibi, and
  drops the `(srfi 26)` import, which nothing uses, and the export of
  `<>`, which the sample exports without defining (D7 makes that an error)
  and the SRFI makes (srfi 26)'s: M15-13's `(srfi 26)` leaves `<>` unbound,
  its macros' literal, so a program's `<>` is unbound too, which 148's
  literals match, `em-cut` with 26's `cut` in one program. Its macros
  expand in continuation-passing style (`ck`), each `em-syntax-rules` a
  chain of `begin` definitions, so its tests stress the expander's speed
  and depth: its 142 tests, which import `(srfi 2)` (`and-let*`), expand
  and run in 0.67 s through `bazel-bin/scheme` (one run, this machine, load
  4-5; hello world 0.2 s).
- **Use-site scopes** (Flatt 2016) go only on a body's uses of the macros
  that body binds (its `define-syntax`, `define-syntax-parameter`, aliases
  and splicing keywords): a use of any other keyword, imported, global or
  an enclosing body's, gets none, as in Racket's expander, which adds one
  only when the macro's binding is in the same definition context (a macro
  defined elsewhere has no identifier that a definition the use makes could
  capture). Measured first on 148: `(em (em-quote (em-fact '(1 1 1))))` took
  5.6 s with a use-site scope on every body macro use, 0.3 s with this,
  hello world 0.2 s (one run each, this machine, load 4-5): `em` expands in
  a `(let () ...)` body, where each step of the CK machine added a scope to
  everything it passes on, so its scope sets, and the time to open each
  piece of syntax, grew with the number of steps. (Corrected by M15-56's
  design: until then every body macro use got one, which D3 didn't say.)
- **Scope sets** (`scheme.reader.ScopeSet`) are immutable, ordered by
  scope id, and reach a compound form's parts lazily (`Syntax.open`). A
  set of up to 64 scopes is a sorted array; a bigger one is a big-endian
  Patricia trie on the ids (Okasaki and Gill 1998), persistent, so a set
  made from another shares all but the path it changed, as Racket's
  expander's sets (intmaps) do. Each size has one representation and a
  trie one shape per set, so equality compares them as they are. Why: each
  level of a nested binding form adds a scope to everything inside it, so
  an identifier at depth d has d scopes, and a sorted array per set, copied
  a level at a time, made nested `let-syntax` (R7RS's, not only SRFI
  147's) cost memory quadratic in the depth: 20,000 levels ran out of an
  8 GB heap, and now need 73 MB and 1.8 s (`//tests:space_let_syntax_deep`
  runs them under 256 MB). Measured on this machine (interleaved A/B, 1-min
  load 5-9 from other agents' work): 5,000 nested levels 1.81 s and 498 MB
  of heap before, 0.10 s and 17 MB after; SRFI 148's and 130's tests,
  expansion-heavy, and expanding the prelude without its image unchanged
  in time (148's in a warm engine 162 ms before, 165 ms after; cold runs
  within 2%) and in the smallest heap they run in (9 MB, 9 MB, 5-6 MB).
  *Rejected:* tries for every size: 148's tests needed 12 MB instead of 9,
  most sets having a few scopes, which a trie spends a node each on.
- **Where top-level bindings are kept (plan.md M17-15).** A top-level
  binding (an import, a definition's or a keyword's) is kept at a scope,
  the newest of its own that can keep any: a unit's top-level scope, or a
  macro use's or a top-level splicing form's. A unit's namespace is kept at
  its top-level scope. No table of the context's lists the units, their
  namespaces or their bindings. A lookup goes through the scopes of its
  identifier that can keep bindings, and finds every binding it may refer
  to, since a binding's scopes are all among those of an identifier that
  refers to it. This is Racket's expander's design, for its two reasons
  (racket/src/expander/syntax/scope.rkt): *"we pick the most recently
  allocated scope to make a binding search faster and to improve GC, since
  non-nested binding contexts will generally not share a most-recent
  scope"*. What it is for here is D15's "What a context keeps of a finished
  program". A lexical binding form's scope keeps nothing: an expansion's
  own bindings stay in a table of that expansion's, as before. A scope set
  knows whether it, and each subtree of a big one, has a scope that can
  keep bindings, so a deeply nested identifier's lookup doesn't walk its
  many lexical scopes.
  - *The prelude image* (D13) writes what is reachable from the interaction
    environment, the libraries' exports and their bodies: each scope found,
    with what it keeps, until no new one turns up.
  - *Rejected:* a map in the context, weak in the scope (a namespace's
    closures reach their code, whose top level is the scope, so an entry's
    value keeps its key); the bindings kept at the unit's top-level scope
    whatever their other scopes (one that a library's macro introduces has
    the library's top-level scope and the macro use's, not the program's,
    so every program's would gather at the library, which lives as long as
    the context); taking a program's bindings back when its run ends
    (`eval` in a debugger, a continuation and a returned procedure can all
    still use them).
- **Template extensions (SRFI 149, plan.md M15-56).** R7RS's `syntax-rules`
  here has had them since M3-03: a pattern variable followed in a template
  by more ellipses than in its pattern, and an ellipsis after a template
  element that already ends in one (`(a ... ...)`), which R7RS §4.3.2 and
  §7.1.5 make errors and D18's table records as accepted. Their meaning is 149's:
  a variable is iterated by its pattern's number of ellipses, the outermost
  around it, and repeated for the innermost excess ones (*"the input
  elements by which it is replaced in the output are repeated for the
  innermost excess instances of <ellipsis>"*; the SRFI's post-finalization
  note: R6RS implementations repeat for the outermost, chibi-scheme, the
  sample's source, for the innermost); consecutive ellipses mean nested
  subtemplates (`(a ... ...)` flattens). So `(srfi 149)` exports (scheme
  base)'s `syntax-rules`, one binding, as the SRFI's specification asks
  (*"The only export of (srfi 149) shall be syntax-rules with the same
  binding as syntax-rules from (scheme base)"*).
  - *No `srfi-149-compatible` feature*, which the post-finalization note
    recommends where (scheme base)'s `syntax-rules` has 149's semantics:
    D21 adds no feature for a library, and with one binding `(library (srfi
    149))` tells the same.
  - *Corrected by M15-56's design:* plan.md's M15-56 and docs/srfi.md's
    survey first said `(srfi 149)` would export a variant, (scheme base)'s
    keeping D18's syntax errors for these templates. It never raised them,
    and D18 had no row for them; making them errors now would reject
    templates that chibi-scheme (D19's reference) and Kawa accept, for no
    gain in conformance (R7RS leaves an error's behaviour open, as D18's
    own "accepted" rows do).

### D4. Delimited capture internally; `guard` uses a prompt; SRFI 226 and 248 on them

- The runtime supports prompts with tags. A capture stops at the nearest
  prompt with a matching tag.
- `guard` is a prelude macro over the procedure `%guard`, which takes the
  body as a thunk and the clauses as a procedure. It installs a handler, and
  inside it a prompt (with a fresh tag), which calls the body (D13, "A tail
  call to an internal prompt").
  On `raise`, the handler captures up to the guard's prompt (only the frames
  between `raise` and `guard`), returns to the guard frame, rewinds `DynEnv`,
  and evaluates the clauses there, in the guard's own continuation as the spec
  requires. If no clause matches, it reinstates the captured segment, under a
  new prompt with the same tag, and re-raises with `raise-continuable` in the
  original dynamic environment.
- It needs no expander support: `%prompt` is `%call-with-prompt` with a thunk,
  and the capture is `%capture-to-prompt` (M2-03), so `%guard` is ordinary
  prelude Scheme.
- Why: the §7.3 reference `guard` captures a full continuation on every
  entry, which is too slow. A prompt gives exact R7RS semantics at a cost
  proportional to the distance between `raise` and `guard`.
- Prompts were not exposed to Scheme code in v1. SRFI 226 exposes them
  (D21), as below.

**SRFI 226 and 248 (M15-58).** 226's prompts, continuations and marks are
this runtime's, made visible; 248 follows from them. M15-59 and M15-60
implement what follows; the sample implementation (R6RS, Chez Scheme's
`syntax-case`) is a reference, not a port.

- *Prompts are D4's.* A 226 prompt tag is a tag `%call-with-prompt` takes:
  `make-continuation-prompt-tag` makes a fresh one, and the default tag is
  one constant. `call-with-continuation-prompt` marks its own frame, the one
  that waits for `%call-with-prompt`, with the tag (a mark no program can
  read), and keeps the abort handler in it: an abort makes the prompt return
  a value only it knows, and it calls the handler in tail position, so the
  driver has nothing to keep or to flatten. The mark puts every prompt in
  the dynamic environment, under what is installed inside it, so an abort, a
  capture and an application find theirs there, and raise a violation before
  any after-thunk runs, without a walk of the frames. A barrier
  (`call-with-continuation-barrier`) is a prompt with a tag of its own. The
  program's root prompt, each REPL form's, the
  initial continuation's (`call-in-initial-continuation`) and a 226
  promise's are default-tag prompts.
- *`call/cc` is delimited by the default prompt.* A FULL capture stops at the
  nearest default-tag prompt, as a DELIMITED one stops at its tag. An R7RS
  program installs no default prompt but its root's, so nothing it sees
  changes. Until a program loads `(srfi 226 prompt)` the runtime looks for no
  prompt (an assumption, `noPrompts`), so an R7RS program pays nothing for
  them. From then on a `call/cc` the compiler proved escape-only
  (`%call/ec`, M5-04) captures like any other: a composable continuation can
  bring its receiver back elsewhere, where its `k` is still the first
  `call/cc`'s continuation, which an escape to the nearest copy isn't.
- *Non-composable continuations* (`call/cc`,
  `call-with-non-composable-continuation`) are today's FULL continuations.
  Invoking one replaces the frames up to its prompt with copies of its own
  (rule 3), where 226 keeps the frames the two continuations share: the
  same values, after-thunks and marks either way (`%rewind` already finds
  the winders' common ancestor), so only frame identity, which no program
  sees, differs.
- *Composable continuations* (`call-with-composable-continuation`, `shift`,
  248's handlers' `k`) are a DELIMITED capture that doesn't abort: the
  driver takes the segments up to the tag's prompt and puts them back as
  pending, as FULL does, then calls the receiver. Applying one aborts
  nothing: its segments go on top of the applier's pending ones, from
  copies, so an application in tail position is a tail call. Two things a
  FULL continuation doesn't need:
  - *A relative dynamic environment.* What was installed between the prompt
    and the capture (winders, and frames' marks, below) is replayed onto
    the applier's: the before-thunks run (`%rewind` from the applier's
    winders to them on top), and the mark frames are pushed again over the
    applier's. So each environment knows the one it extends, and a form
    that installed one (`dynamic-wind`, `parameterize`,
    `with-exception-handler`, `guard`) goes back to that when its body
    returns, not to a variable's value: its frame may be the applier's copy.
    An R7RS program's FULL continuation keeps its absolute environment; one
    captured under a 226 prompt, invoked under another with its tag, goes
    onto that prompt's.
  - *Fresh frame identities.* A composable continuation may be applied
    within its own extent, so two copies of one frame can be in one
    continuation. Each frame an application resumes gets a fresh arguments
    array (after the prologue it holds only the closure), so marks' owners,
    below, and tools' `isSameFrame` (D13, "Ending a guard's frames for
    tools") tell the two apart. Tools see such a frame as a new activation,
    as an application of the continuation is.
- *Continuation marks live in the dynamic environment, keyed by frame.* A
  continuation frame, in 226's terms, is a frame waiting at a non-tail call
  site with the tail calls made from it (a trampoline's loop, "Calls and
  tail calls"), or a prompt's driver waiting on its pending head. Its
  identity is the arguments array of the waiting frame (the "owner"):
  every copy of a frame shares it ("Copying a frame"), so a frame resumed
  from a copy, under torture or a re-entered continuation, is still the
  frame that set its marks. A driver's own calls are owned by its pending
  head's frame, or by its own frame when nothing is pending.
  - *Representation.* `DynEnv` gains a field, `marks`, the top of a
    persistent chain: a frame that has marks has a node of its own
    (`MarkFrame`, M15-59), `{owner, marks, below, under}`, its marks a
    short association list, `under` the environment it was pushed onto.
    Popping a node restores `under` itself when the winders,
    parameterization and handlers are still its, so what compares
    environments by identity (`%call/ec`'s escape) sees no change. The
    current parameterization and handler stack stay fields, read
    in O(1); `call-with-immediate-continuation-mark` reads the top node if
    its owner is the current frame; `current-continuation-marks` walks the
    nodes down to the nearest default-tag prompt's (O(frames with marks),
    which is what 226's `continuation-mark-set->list` returns anyway).
    Every capture records `DynEnv`, so it records its frames' marks, and
    nodes are immutable (rule 3: a shared segment's marks are shared too).
  - *Setting one.* `with-continuation-mark` is a tail call of the primitive
    `%mark-frame key value thunk`, which returns a request whose element 0
    is a sentinel, not a procedure: only a trampoline, the one making the
    current frame's tail calls, ever sees it (its `TailCalls` tells it from a
    foreign executable, on that specialization's path alone). If the top
    node is the frame's own,
    it replaces the key's mark and goes on with the thunk in the same loop,
    so a tail loop that sets a mark in every iteration keeps one node (rule
    5 with marks, a `tests/space/` case in M15-59). Otherwise it pushes a
    node and runs the thunk and its tail calls in a loop of its own, which
    pops the node when a value comes back. A mark set in that loop finds the
    node on top; partial evaluation can't tell, and inlined the loop into
    itself until Graal gave up ("Too deep inlining"), so compiled code there
    leaves for the interpreter instead of pushing.
  - *Popping one.* When a value comes back to the frame: in that loop, or,
    for a frame that suspended, when the driver resumes its segment (the
    node whose owner is the resumed frame's goes). A capture pops nothing:
    the frame suspends with its node in the `DynEnv` the capture records.
    An error leaving the frame (D8's (g)) is raised at its call site with
    the node in place (the handler sees the raise's marks) and pops it if
    the handler returns. Catchers restore an absolute `DynEnv`, as now.
  - *How the torture modes cover them.* Every non-tail call made inside a
    marked frame's extent suspends that frame with its node, so the pop on
    resume runs at every such call: from copies, twice, under shared
    torture (the node shared, never changed), and in place under owned
    torture; a deep recursion that marks every frame spills, and resumes
    the same way (rule 4). M15-59 adds marks to `tests/spec` and runs
    226's tests in every mode, as every suite does.
  - *What a program that sets no mark pays: nothing we could measure* (the
    bar M15-59 was held to: first runs and steady state, JIT and native, interleaved, no
    slower, continuation-heavy programs included). All that marks need
    waits on one assumption, `SchemeLanguage.noMarks`, valid until the first
    mark: the pops of the drivers and of `raiseHere`, and the owner a
    flattened prompt's marker records (before any mark, the marker stands
    for its frame). The root prompt's driver runs as host code, so a driver
    keeps the assumption in a field. The prototype below was slower where
    programs capture because its driver's loop read the prompt frame's
    arguments for every marker: an object that may escape in a loop is
    allocated before it, so a prompt inlined into its caller allocated an
    arguments array. And the request's own specialization, inlined by the
    host compiler, made the native image's first caught `raise` loop 1.16
    times slower; the foreign-call one is cut from host inlining.
    Measured against `main` with a second copy of it as the control, 1-minute
    load 6.1-9.9, medians of 9 to 26 interleaved runs a build on the JIT and
    of 4 on the native image (`fib`, `tak`, `deriv`, `cpstak`, `ctak`,
    `fibc`, and loops of caught `raise`s, `parameterize` and a generator),
    geometric means (the control's in brackets): JIT, first iteration 1.004
    (0.997), steady state 1.005 (1.001); native, 0.990 (1.001) and 0.995
    (1.006). Bootstrapped 95% intervals against both copies of `main`: the
    JIT's 1.000-1.014 and 0.999-1.011, so a cost of 1% isn't excluded, but
    no program's own interval excludes 1.
  - *Rejected:* a mark position counter bumped by every non-tail call
    (Racket BC's `cont_mark_pos`): a cost on every call (M9-02's stack-use
    counter alone made `fib` 1.06 times slower until its inlined check
    went); marks in frame slots, found by walking Truffle's stack
    (`iterateFrames`): every parameter read O(depth), a caller's frame
    can't be written without deoptimizing it, and spilled frames aren't on
    the stack; a flag on the segment that set marks (a driver must also
    own nodes for frames it holds as stand-ins, which an owner covers).
- *Parameterizations and handlers are marks, and R7RS's forms are 226's.*
  226 makes the parameterization and the exception handler stack marks, so
  they are the node's fields. `parameterize`'s and
  `with-exception-handler`'s bodies, and `raise-continuable`'s handler
  call, become tail contexts (226); R7RS's forms are the same procedures
  and syntax, and nothing R7RS can observe changes but the space their
  bodies' tail calls take. `make-parameter` is R7RS's and 226's; a
  `(srfi 39)` parameter is the same object.
- *`guard` keeps D4's capture, without its internal prompt.* 226's
  `guard` puts its body in tail context and aborts to "the continuation of
  the guard expression or the most recent default prompt, whichever comes
  first"; for a program with no default prompt but its root's, that is
  R7RS's `guard`. `%guard` installs its handler and a delimiter (a fresh
  tag, and the environment to restore) as marks on the guard's frame, and
  tail-calls the body; the handler's capture is a DELIMITED capture to the
  delimiter or the nearest default prompt, which the trampoline or driver
  holding the delimiter ends as a driver ends one to its prompt. The cost
  stays proportional to the distance between `raise` and `guard`, the Java
  stack stays constant, and if no clause matches, the frames are
  reinstated with the handler removed and `raise-continuable` raised in
  them, as now. M15-60's bar: M13-09's caught-raise loop and a
  `parameterize` loop no slower, JIT and native.
- *`dynamic-wind` is the same procedure;* winders stay a `DynEnv` field
  that only `%rewind` changes ("Dynamic environment"). 226's
  `unwind-protect` and `call-with-continuation-barrier` are prelude
  procedures over it and a barrier mark.
- *Promises: one type, two `delay`s.* 226's promise body runs in an initial
  continuation with the `delay`'s parameterization, an exception in it is
  raised again as `&uncaught-exception` in each `force`, and its
  `make-promise` wraps a promise; R7RS requires the body to run in
  `force`'s dynamic environment and `make-promise` of a promise to return
  it, and 226 says it breaks compatibility on purpose. R7RS is the target,
  so `(scheme lazy)`'s `delay`, `delay-force` and `make-promise` keep
  R7RS's semantics, and `(srfi 226 promise)`'s `delay` and `make-promise`
  have 226's; both make the one promise type, which carries how its body
  runs, so `promise?` and `force` are shared, and `(srfi 45)`'s too.
- *SRFI 248.* `raise`, `raise-continuable` and `with-exception-handler`
  are R7RS's, re-exported. `with-unwind-handler handler thunk` installs a
  handler and a delimiter on its frame, as `guard` does; on a raise, the
  handler captures to the delimiter (D4's capture), aborts, and calls
  `handler` with the raised object and `k`, in the continuation and
  dynamic environment of the `with-unwind-handler` call. `k` is the
  composable continuation of the captured frames, wrapped so that applying
  it installs the `with-unwind-handler` again around them (248's
  continuation "up to and including" its call, a deep handler).
  `empty-continuation?` is true of a `k` with no frames: a
  `raise-continuable` in the thunk's tail context, whose handler call is a
  tail call. 248's `guard` with a continuation variable is `(srfi 248)`'s
  own syntax; its one-variable form is R7RS's.
- *Conditions.* 226's condition types (`&continuation`,
  `&uncaught-exception`, `&parameterization`, `&continuation-marks`,
  `&exception-handler-stack`) are SRFI 35 condition types (M15-51); the
  R6RS parents they name come from there too. Until M15-51 the libraries of
  M15-59 raise a continuation violation as an error object, whose one
  irritant is the prompt's tag, and export its constructor, predicate and
  accessor, but not `&continuation`.
- *Which task.* M15-59: `(srfi 226 prompt)`, `(srfi 226 continuation)`,
  `(srfi 226 shift-reset)`, `(srfi 226 inspection)` and
  `(srfi 226 continuation-mark)` (226's R7RS names, D21), on the runtime
  above. M15-60: `(srfi 226 parameter)`, `(srfi 226 fluid)`,
  `(srfi 226 call-in-initial-continuation)`, `(srfi 226 promise)`,
  `(srfi 226 exception)` and `(srfi 226 condition)`, R7RS's
  `parameterize`, `with-exception-handler` and `guard` moved onto marks,
  `(srfi 248)`, and the composite `(srfi 226)`.
- *Left to the threads group (M16).* `(srfi 226 thread)`,
  `(srfi 226 thread-local)`, `(srfi 226 interrupt)` and
  `(srfi 226 time)` (its time objects are SRFI 18's, whose timeouts are
  their only use), and `make-thread-parameter` and `define-thread-fluid`.
  Threads give each thread its own current `DynEnv` (a Truffle
  `ContextThreadLocal`); a thread starts with a default prompt and the
  parameterization of its creator, as a 226 promise does. Until then
  `(srfi 226)` exports every name but these, and `(srfi 226 parameter)`
  and `(srfi 226 fluid)` all but the thread ones.
- *The prototype of M15-58* (branch `M15-58-marks-prototype`, not merged): `DynEnv`'s
  node chain, owners, `%mark-frame` and `%immediate-mark` as above, enough
  for `with-continuation-mark`, `call-with-immediate-continuation-mark`
  and a mark list. Its checks pass interpreted, compiled immediately and
  under both tortures and natively: the marks a frame sets, replaced in
  tail position, kept per frame across non-tail calls, a 100,000-iteration
  tail loop that marks every iteration with one node, a 200,000-deep
  marked recursion (it spills), and a continuation re-entered three times
  inside two marked frames. Every existing test passes but
  `PrimitiveRegistryTest`'s list of each primitive's error calls, which
  its new primitives aren't in.
  - *Measured.* Frozen copies of `main` (at #364) and of the prototype,
    an Apple M3 Max shared with other agents, each run a process of 8
    iterations of ecraven's harness with bench-check's inputs (and 10 of
    four dynamic-environment loops of ours: `parameterize`, a caught
    `raise` every seventh `guard`, `dynamic-wind`, a `call/cc` generator),
    the first iteration and the median of the last six, medians over
    interleaved rounds, every run started and ended below a 1-minute load
    of 10. Five rounds of 15 programs (load 4.4-8.9): `fib`, `tak`,
    `takl`, `cpstak`, `deriv`, `browse`, `mazefun`, `peval`, `string`,
    and the `parameterize` and `dynamic-wind` loops within noise, JIT
    (steady state 0.986-1.016 of `main`'s) and native (0.975-1.016,
    `peval` 1.059 in one set and 1.014 in the next). Programs that capture
    or escape did not: steady state, JIT and native, `fibc` 1.14 and 1.09,
    `ctak` 1.04 and 1.05, the `guard` loop 1.09 and 1.01. Six rounds with
    an A/A copy of `main` (load 4.9-8.5, one run that ended over 10 left
    out): the copy's steady states 0.94-1.03 of `main`'s (geometric mean
    0.989 JIT, 0.996 native), and the prototype again `fibc` 1.15 and 1.09, `ctak` 1.03 and 1.05,
    `guard` 1.06 and 1.02, whether or not the driver tests for marks
    before finding the resumed frame's owner. A third copy without the
    request's specialization (five rounds, JIT) was as slow (`fibc` 1.16,
    `ctak` 1.06, `guard` 1.06): the cost is not in the specialization but
    in the owner threaded through the drivers' and `%call/ec`'s calls and
    `DynEnv`'s extra field, which M15-59 measures apart before it builds on
    them.

### D5. Java builtins never call Scheme

- Java builtins are leaf operations. A builtin that must invoke a procedure
  (`apply`, `call/cc`, `eval`, `load`, and the continuation internals such
  as `%capture-to-prompt`: the primitives whose `PrimitiveSpec.Result` is
  `TRANSFERS_CONTROL`) does it **only by returning a `TailCall` request** to
  its call site's trampoline.
- Anything that needs a non-tail call (`map`, `for-each`, `vector-map`,
  `string-for-each`, `call-with-values`, `dynamic-wind`, `raise`,
  `with-exception-handler`, parameter converters, `call-with-port`) is
  written in the Scheme prelude on top of `%`-primitives.
- Why: Java frames can't be captured. If no Java frame ever sits between two
  Scheme frames, every continuation is capturable, and R7RS's rule that
  `map` must not change earlier results on re-entry holds automatically.

### D6. Top-level programs and the REPL

- A program, or a library body, compiles into **one root** with the program's
  prompt around it. Top-level definitions store into global cells. Re-entering
  a continuation captured in one top-level form therefore carries on through
  the forms that follow it.
- Each REPL input is its own root and its own prompt.
- `eval` and `load` compile, then tail-call the resulting root (D5).

### D7. Libraries and globals

- Each library is instantiated once per context, on first import. Its globals
  are cells, and exports map names to cells. Assigning to an imported binding
  is an error.
- Every global cell has an `Assumption` that is invalidated on redefinition.
  An assignment (`set!`) is a store to the cell; only invalidating the
  assumption, the first time, is runtime code (`@TruffleBoundary`), behind an
  `isValid()` test that compiled code reads as a constant: the pattern of
  GraalVM's partial evaluation paper (Würthinger et al., PLDI 2017, §3.3,
  Figure 5). The whole assignment was a boundary until the Truffle guidance
  audit, a runtime call on every `set!` of a global in compiled code: a
  compiled loop of two `set!`s took 1.75 times as long (0.124 s against 0.071
  s an iteration, 3 interleaved JVMs each).
- **A read of a global keeps no value (plan.md M17-15).** While a cell's
  assumption holds, the cell has its value in a second field that partial
  evaluation takes for final (`GlobalCell.stableValue`,
  `@CompilationFinal`), which the first assignment or redefinition clears
  as it invalidates the assumption. `GlobalRef` reads that field, and caches
  only the assumption. It used to cache the value, which a read that never
  runs again, as a top-level form's never does, kept after the global was
  assigned.
  - *Rejected:* the value cached weakly (`@Cached(weak = true)`). It folds
    to the same compiled code and is as fast (over 14 of ecraven's programs,
    first iterations and steady states within 0.02 of the field's, JIT and
    native), but it is a `WeakReference` for every read in the program's
    code, which each collection processes, for what one field of the cell
    does.
- Standard libraries are `.sld` files under `src/prelude/`, built on an
  internal primitive library `(r7rs %primitives)`. User libraries are found on
  a search path (`-I dir`).
- `environment` returns a fresh environment importing the given libraries.
  `interaction-environment` is the mutable REPL environment.
- **Exports and imports name one binding each (§4–5 audit).** R7RS §5.6.1:
  an export spec's identifier *"names a single binding defined within or
  imported into the library"*, so exporting a name the library neither
  defines nor imports is a syntax error when the library loads, and so are
  two export specs with one external name and different bindings. R7RS
  §5.2: *"In a program or library declaration, it is an error to import the
  same identifier more than once with different bindings ... However, a REPL
  should permit these actions"*: a syntax error in a program or a library,
  while in the interaction environment the last import wins. Importing one
  binding twice (from two libraries that re-export it, or under two names)
  is fine. Redefining an imported name with `define` in a program shadows
  the import (D15), which R7RS also calls an error but which is cheap to
  allow and deliberate when written.
- **Auxiliary syntax is bound.** `else`, `=>`, `...` and `_` (R7RS §4.2,
  §4.3.2, Appendix A) are core-form keywords of `(r7rs %primitives)` that
  are a syntax error wherever they're expanded; `syntax-rules` literals
  match them by binding (`free-identifier=?`) as before, and `...` and `_`
  in patterns by name. They used to be unbound cells, so `else` as an
  expression was an "unbound variable" when it ran, and the libraries that
  export them exported variables nothing defined. With `unquote` and
  `unquote-splicing`, they are SRFI 206's auxiliary syntax of their names,
  and syntax parameters (D3, "Auxiliary syntax keywords").

### D8. Errors

- Any Scheme object can be raised. `raise`, `raise-continuable` and
  `with-exception-handler` live in the prelude and work through
  `DynEnv.handlers`. Calling a handler does not unwind the stack.
- Leaf Java code reports errors such as `(car 1)`, an out-of-range index, or
  a missing file by throwing `SchemeError` (an `AbstractTruffleException`)
  carrying an `SErrorObject { message, irritants, kind }`. The operation that
  called the builtin catches it and calls Scheme `raise` **in the same frame**.
  The error therefore reaches Scheme handlers exactly as if `raise` had been
  called there.
- `kind` is one of `FILE`, `READ` or `OTHER`, and is what `file-error?` and
  `read-error?` test.
- Internal Java exceptions (`NullPointerException`, `ClassCastException`,
  assertion failures) are **never** converted. They crash as internal errors,
  so bugs can't hide behind Scheme handlers.
- An uncaught `raise` at top level prints a message and exits with a nonzero
  status. Differential tests compare stdout and the exit status, never the
  wording of error messages.
- **Messages: one form (M14-07).** R7RS leaves an error's wording to the
  implementation, and no suite or differential test compares it (above), so
  nothing held it to a form until M14-07. Every error the implementation
  makes now says which procedure or form, which argument, what it expected
  and what it got, and where, in this form:
  - *An error object, as `error` makes one* (R7RS §6.11): the message is
    `<who>: <what is wrong>`, and the irritants are the data it is about.
    `<who>` is the procedure as the program calls it (the public name when
    a prelude procedure calls a primitive for it: `newline`, not
    `%write-char` or `write-char`), or the syntactic keyword. The message
    never repeats an irritant, so `error-object-message` is a sentence and
    `error-object-irritants` the values: R7RS §6.11's own example,
    `(error "null-list?: argument out of domain" l)`, and what D9's
    circular lists already did (the list is the irritant, `eq?` to the
    argument).
  - *An argument:* `<who>: argument <n> is not <what it expected>`, the
    argument the irritant: `car: argument 1 is not a pair: 1`,
    `vector-ref: argument 2 is not an index from 0 to 1: 5`, `/: argument
    2 is not a nonzero number: 0`. `<n>` counts the call's arguments from
    1 (through `apply` too), and out of range is the same form with the
    range. An argument whose element is wrong (`list->string` of a list
    with a non-character) is `<who>: argument <n> has an element that is
    not <what>`, the element the irritant.
  - *A call:* `<who>: expected <n> arguments, got <m>` (`1 argument`; `at
    least`, `<n> to <m>`), `<who>` the procedure's name or, for an anonymous
    one, the name tools give it (`<lambda@file.scm:3:5>`, D13); a call of
    something that isn't a procedure is `application: not a procedure`,
    the value the irritant.
  - *What isn't one procedure's or form's use:* `unbound variable: foo`
    (the symbol the irritant), and an uncaught `raise` of a non-condition,
    `uncaught exception: <obj written>` (the guest object is the raised
    object itself, D10).
  - *Syntax errors,* from the reader and the expander (D13, D18): the
    message is `syntax error: <what is wrong>`, the form, when there is one,
    the irritant (`syntax error: if takes 2 or 3 subforms: (if)`), and the
    location is the form's or, from the reader, the line and column where
    the datum went wrong. `read` at run time raises a read error, `read:
    <what is wrong> at line <l>, column <c>`: a port has no source section,
    so the position, in the port's text, is in the message.
  - *Printed* (the launcher; `PolyglotException.getMessage()` and
    `getExceptionMessage`, D10): the message, then `: ` and each irritant
    written (`write`), separated by spaces; a message that ends with `:`
    already (`(error "bad input:" 42)`) gets only the space.
  - *Where* is not in the message: it is the error's source location
    (D13): a syntax error's form, otherwise the innermost frame that isn't
    internal (above, "Errors as Truffle exceptions"), what an embedder reads
    with `getSourceLocation()`. The launcher prints `ERROR: <file>:<line>:
    <column>: <printed message>` (`file` the source's name), the form in
    which Truffle's stack traces name a location (`even?(lib.scm:12:3)`,
    D13), or `ERROR: <printed message>` when there is none (an `eval` of a
    datum has no source). An error object has no location of its own, so
    the one that `eval` or `load` raises for a syntax error (R7RS §6.12,
    D13) starts its message with the form's, in that form, when the form
    has one (a file `load` reads has, `eval`'s datum has not); one from
    `syntax-error` keeps the message and irritants it was given.
  - *Options:* the launcher's and the language's option errors are
    `<option> ...: <why>` with the value given, as M10-04 made them
    (docs/usage.md, "Options"); they already follow the form and stay.
  - *Cost:* none on a fast path. A message is built on the error path,
    behind a boundary, and an argument's position is a constant at the
    site that checks it.
  - *The audit (M14-07) found,* before this: (1) a primitive's error named
    it and the value, but not the argument's position, with the value in
    the message rather than the irritants (but for D9's lists and the file
    errors), in a dozen phrasings (`not a valid index (0 to 2): 10`, `index
    5 out of range for (1 2)`, `end 1 is before start 2`, `5 is out of
    range [0, 1]`, `not a integer`), some under another procedure's name
    (`(newline 1)` was `write-char`'s error), and `expected 1 arguments`;
    (2) a procedure's arity error, `wrong number of arguments: expected 1,
    got 0`, and `not a procedure: 1` named no procedure; (3) the prelude's
    `error` calls (`map`, `for-each`, `member`, `assoc`) named no
    position, and `%error` (`case-lambda`'s) wrote its irritants into the
    message as well, so they printed twice; (4) the expander's errors named
    the form and put its location in the message, `(t.scm, line 1, column
    1)`, where the launcher printed none for a run-time error; a
    `define-record-type` whose constructor names a field the type hasn't
    is an error when the definition runs (D18), worded
    `define-record-type: x is not a field of point`; (5) the reader gave a
    line and no column, as `syntax error: unexpected end of input (line 2)
    (t.scm)` in program text and `unexpected ')' (line 1)`, naming no
    procedure, from `read`; (6) the options' errors followed the form.
    Left as they are: a prelude procedure that takes a procedure
    (`dynamic-wind`, `call-with-values`, `vector-map`, ...) doesn't check
    it, so a wrong one is the call's `application: not a procedure`,
    located at the program's call of the prelude procedure. And an unbound
    variable's error, and a call's of a non-procedure, are thrown out of
    the frame they happen in and raised in its caller's (a global read stores
    no bytecode index), so they are located at the call of the
    procedure they are in, and at a program's top level, which nothing
    called, nowhere: the launcher prints them without a location.
  - *Checked by:* `PrimitiveRegistryTest` calls every primitive in the
    registry (a %-primitive through the public procedure that calls it)
    with arguments that are each of a wrong type or out of range in turn,
    and checks the message names it, the argument's position and the
    value; `SyntaxErrorLoadTest` has the reader's and the expander's
    errors with their locations; docs/usage.md shows the launcher's output
    for a raised non-condition, an error object with irritants and a
    syntax error, in a block `//tests:readme` runs.
- **An uncaught error runs the after-thunks it skips (M7-06).** When an
  error no handler catches leaves a root prompt (a program, a REPL input, a
  library body, an embedder's call, D10), the prompt first runs the
  after-thunks of every `dynamic-wind` it leaves, innermost first, each in
  its own dynamic environment, through the prelude's `%unwind-root` (the one
  `%rewind`, as `exit` does; D5: the prompt is not a builtin, and the
  thunks are Scheme). Then the error goes on to the launcher or the
  embedder. R7RS §6.10: *"before is called whenever execution enters the
  dynamic extent of the call to thunk and after is called whenever it exits
  that dynamic extent"*; R7RS doesn't say what an uncaught error does
  (§6.11 only says how handlers are found), and the context goes on after
  it (the next REPL input, the embedder's next call), so control has left
  those extents, as it does when `exit` runs them (§6.14). Before M7-06 they
  didn't run; chibi-scheme doesn't run them for a program either, so no
  differential test covers it.
  - An after-thunk that raises an uncaught error replaces the error: the new
    one leaves the after-thunks outside it in turn, so they still run. One
    that transfers control (calls a continuation of the prompt, exits) ends
    the unwinding there, as an escape from an after-thunk during a jump
    does: the prompt goes on from where it went, and returns its value.
- **Errors as Truffle exceptions.** An error that leaves Scheme is a
  `SchemeError` whatever was raised (D10: the exception *is* the raised
  object, and answers every other interop message as it). What it answers
  as an exception, to another language through `InteropLibrary` and to an
  embedder through `PolyglotException` (docs/embedding.md has the table;
  `EmbeddingTest`, "Errors as Truffle exceptions", checks each):
  - `isException`; `getExceptionType` `RUNTIME_ERROR`, or `PARSE_ERROR` for a
    syntax error (D13), with `isExceptionIncompleteSource`;
    `getExceptionMessage`, the message `PolyglotException.getMessage()`
    shows; no cause (`hasExceptionCause` false: Scheme raises one object,
    and an error that replaces another, from an after-thunk or a handler,
    replaces it).
  - **Its source location is the innermost frame that isn't internal**:
    the frame the guest stack trace starts with, since Truffle leaves the
    prelude's frames (internal sources) out of `getPolyglotStackTrace()`.
    Before, it was the innermost frame with a location of any kind, so an
    error in a procedure that `map` called in tail position was located in
    `lists-vectors.scm`, a frame the trace didn't show.
  - **The prelude's frames stay out of the trace when they were on the
    heap.** A resumed frame runs in the Bytecode DSL's continuation root,
    which Truffle never sees as internal (docs/upstream.md, "Continuation
    roots are never internal"): so an error unwinding through a spill's
    pending frames ("Spilled frames in tools") passes only through those of
    code that isn't internal, and each user frame is then the location of
    the one inside it, its call of the prelude's code (a recursion through
    `map` 30 deep showed 30 `map` frames). The location skips a resumed
    frame whose procedure is internal. A prelude frame *running* resumed
    when the error passes (a `for-each` re-entered through a continuation)
    still shows, until Truffle fixes it: the Bytecode DSL in 25.5 generates
    the root's `translateStackTraceElement`, so the root can't translate it.
  - **The stack trace through interop is Truffle's** (`hasExceptionStackTrace`
    true, `getExceptionStackTrace` is `AbstractTruffleException`'s
    `createGuestStackTrace`): an array of the frames the error left, each with
    its executable name and source location, and `isInternal` for the
    prelude's, which the consumer leaves out as `PolyglotException` does.
    These are `PolyglotException`'s frames, so a spill's and a resumed
    continuation's are there too ("Spilled frames in tools"). Before, it
    was false (D10, M7-06): another language saw no frames at all.
  - **A raised `long`, `double` or `boolean` has Scheme's language view**:
    the exception answers `hasLanguageId`, `getMetaObject` and
    `toDisplayString` for it as `getLanguageView` does for the bare value
    (D10), since delegated to the Java value they had no language and no
    meta object, and `(raise #t)` showed as `true`.
  - `exit` and `emergency-exit` are Truffle's (`closeExited`, D9), an `EXIT`
    with its status, **located as an error would be (M12-08)**: at the
    innermost call of code that isn't internal, the program's call of
    `exit`. Truffle locates an exit at the node `closeExited` is given, by
    its source section, and the primitive's own node, run in place in the
    prelude's `exit`, had only that procedure's: the whole of `exit`'s
    definition. `emergency-exit` gives it a node of its own instead, made as
    the context exits (none on any call path), whose section it finds by
    walking the stack: the current frame's location from a stack trace
    filled in at the primitive's node (so a resumed frame's comes out right
    too), the others' from their call nodes, and a prompt's pending frames
    (its asynchronous stack: a spill's, and every frame under torture) where
    the prompt's driver is. `EmbeddingTest` checks `exit`, `emergency-exit`,
    a primitive a trampoline runs (`apply`'s tail call), a tail call's
    caller, and a spill. **Its stack trace has only the frames on the Java
    stack (M14-03)**, not a prompt's pending frames, as an error's has: under
    torture, `(list (exit n))` in `run` has `exit ?, <prompt> 1` (the
    prelude's `exit`, running resumed), where outside it the trace is
    `run 2, <program> 3, <prompt> 1`, and a spill's pending frames are
    missing the same way. Truffle's exit exception (`closeExited`'s, a
    `ThreadDeath`, not an `AbstractTruffleException`) gets its whole trace
    by walking the Java stack the first time it leaves a call target, and
    the call targets it leaves after that add nothing, so `PromptDriver.unwind`'s
    way (throwing the exception through each pending frame's call target)
    can't give it the frames. Nor can anything else here: a language can't
    attach frames to Truffle's exception or have the walk ask for a root's
    asynchronous frames; calling `closeExited` only after a guest exception
    has unwound through the frames would give the exit the trace of where it
    is called then, the outermost frames; and putting the pending frames on
    the Java stack for the walk means calling through their call targets
    nested, a Java recursion as deep as the trace (AGENTS.md rule 4; up to
    `PromptDriver.MAX_TRACED_FRAMES`, 10,000), with the frames already above
    the prompt still before them, out of order. docs/upstream.md ("A context
    exit's stack trace is the Java stack's") has the feature request and its
    inverted test, `UpstreamExitStackTraceTest`; `EmbeddingTest` asserts
    each mode's trace. `Context.interrupt` and `close(true)` (and the
    resource limits that cancel) are Truffle's too: not `SchemeError`s, so
    no prompt runs Scheme code for them (no handler, no after-thunk; an
    interrupted context goes on with the dynamic environment it had before
    the call, M8-06).
  - *Cost:* none on `guard` and `raise`. `raise` calls the handler and
    `guard` escapes through its prompt (D4): neither throws a Java
    exception. A primitive's error is caught by the operation that called
    it, in the same frame (above), so it leaves no call target, and
    Truffle records frames only as an exception leaves call targets
    (`AbstractTruffleException` makes no Java stack trace). The location
    and both stack traces are computed when asked for. Measured, a
    `guard`/`raise` micro-benchmark (each kernel 200,000 times; the median
    over 6 fresh JVMs of each JVM's median of rounds 4 to 11, the two
    builds interleaved, load 4.7 to 9.0 on the M3 Max), before and after
    this change: a raised symbol 28.4 and 28.2 ms, `(car i)` caught 70.3
    and 70.7, an error 10 frames down 101.1 and 98.9, `error` 30.2 and
    30.7, `raise-continuable` 26.2 and 25.9: the same.
- **Stack traces (M14-04).** The guest stack trace is the one an embedder
  reads (`getPolyglotStackTrace()`, above), and the launcher prints it.
  - *Printed:* after the `ERROR:` line of an uncaught error ("Messages"),
    `bazel-bin/scheme` and the native launcher print the error's guest
    frames, innermost first, one per line as `    at
    run(user.scm:4:3)`: the frame's name, then its source's name, line and
    column, the form in which the `ERROR:` line and Truffle's stack traces
    name a location ("Messages", D13), or `    at <name>` for a frame
    with no location. In a program and at the REPL alike. The frames
    are what an embedder gets, so a spill's and a re-entered
    continuation's are there and a procedure whose tail call raised has
    none, and the standard libraries' are left out. So is the root
    prompt's, `<prompt>` (D6), which is the evaluation of the whole source,
    located at all of it, rather than a call in it. While Truffle doesn't
    see a resumed prelude frame as internal (docs/upstream.md,
    "Continuation roots are never internal"), the launcher also leaves out
    a frame whose source is internal, so the printed trace has none of the
    prelude's in any mode. A run of the same frame, as a recursion leaves,
    is printed once, then `    ... repeated <n> more times`: a recursion
    10,000 deep (`PromptDriver.MAX_TRACED_FRAMES`) would print as many
    lines. An exit prints nothing, as before (its status is the process's,
    D9); a syntax error has no frames; an interrupt prints `Interrupted`;
    an internal error keeps its Java stack trace (above).
  - *Why:* the location alone ("Messages") is the innermost frame. Which
    call led there (a recursion, the frames a continuation brought back,
    a callback through `map`) is what a user needs next, and the trace is
    already what tools and embedders get. *Cost:* none on any path that
    doesn't end the program: the launcher asks for the trace only when it
    prints the error.
  - *Rejected:* `PolyglotException.printStackTrace` (the host's frames, the
    launcher's own among them, after the guest's); each frame as
    `StackFrame.toString()` writes it, as GraalVM's other launchers print
    one (`<scheme> run(../../src/user.scm:4:65-74)`: the path relative to
    the working directory, and character offsets in the file where the
    `ERROR:` line has a line and a column); printing only on an
    option (no other GraalVM launcher asks for one, and an option that
    only adds lines to an error isn't worth a name); leaving out the
    program's `<program>` frame too, which names the top-level form the
    error came from.
  - *The audit (M14-04):* the trace and location of an error (a primitive's,
    `(car 'x)`, and `(raise 'boom)`), an `exit` and an `emergency-exit`,
    for each way a frame can be off the Java stack or in the prelude. Each
    case is a program in `tests/traces`, with `f` calling the code and `g`
    calling `f`. `StackTraceTest` checks every case, in every JUnit mode,
    against `tests/traces/expected`: the embedder's view (location and
    frames) and the launcher's printed trace. `//tests:stack_traces` checks
    the printed traces through `bazel-bin/scheme`'s process, and
    `//tests:stack_traces_native` checks them through the native launcher's,
    interpreted, compiled at once and with the JIT. The JUnit modes without
    torture (the JIT in the background, and compiling at once) give the
    same results, and so do the two tortures. In the
    table, "as plain" means the frames down to the call are those of the
    same program without continuations: the code's frame, `f`, `g`,
    `<program>`. The location is the code's expression unless the row says
    otherwise. The printed trace is the error's frames, without `<prompt>`
    or the prelude's, in every mode and through the native launcher, except
    where the row says otherwise.

    | Case | Error: trace and location | Under both tortures | `exit` | `emergency-exit` |
    |---|---|---|---|---|
    | No continuations (`plain`) | as plain | the same | as plain | as plain, its own frame without a line (a) |
    | A spill (`SpillDepth=5`, 30 deep) | the 31 frames, then `<program>` | the same | the frames on the Java stack only (b) | the same as `exit`, (a) |
    | A capture re-entered once, and twice | as plain: `f`, `g` and `<program>` come from the continuation | the same | `f` only (b) | `f` only (b), (a) |
    | A continuation invoked, `(k RAISE)` | the invoking frame, as plain | the same | as plain | as plain, (a) |
    | `call/cc`'s receiver | as plain, without `call/cc`'s frame (fixed: c) | the same | as plain | as plain, (a) |
    | After an escape through `call/cc` | as plain | the same | as plain | as plain, (a) |
    | `guard` re-raising, no clause matched | `raise`: the body's frame, as plain (fixed: c). A primitive's error: the body's frame is missing, located at the `guard` form (d) | the same | as plain | as plain, (a) |
    | `dynamic-wind`'s before thunk, thunk, after thunk | as plain | `dynamic-wind`'s frame shows in the embedder's trace when it runs resumed (e) | as plain | as plain, (a) |
    | `with-exception-handler`'s handler, for `raise` and `raise-continuable` | the handler, the thunk, `f` | for `raise`, `raise`'s frame shows (e) | as plain | as plain, (a) |
    | The handler, for a primitive's error | the handler, the thunk, `f` | the thunk's frame is missing (d), `raise`'s shows (e); printed without the thunk | as plain | as plain, (a) |
    | `map`, `for-each`, `apply`, `call-with-values` (producer and consumer), `parameterize`'s body | the procedure, `f`: the prelude's frames are left out | the same | as plain | as plain, (a) |
    | A parameter's converter | the converter, `f` | the prelude's lambda that calls it shows (e) | as plain | as plain, (a) |
    | `eval`: a procedure its code calls | the procedure, `f` | the same | as plain | as plain, (a) |
    | `eval`: its datum's own code | a frame named `eval`, located at the program's call of `eval` (a datum has no source), then `f` | the same | as plain | as plain, (a) |
    | `load` | the loaded file's procedure, its top level as a frame named `load`, then `f` | the same | as plain | as plain, (a) |
    | A library's body, from a file and defined in the program | the body's procedure, the body's `<program>`, located in its file or the program (fixed for a library the program defines: f) | the same | as plain | as plain, (a) |
    | An after thunk's error replacing an uncaught one | the after thunk only: the first error has left `f` and `g`, and the thunk runs from the root prompt | `%unwind-root`'s `unwind` shows (e) | the after thunk only | the same, (a) |
    | A primitive a trampoline runs, `(apply car (list 'x))` | `f`, located at the `apply` call | the same | as plain | as plain, (a) |
    | A tail call's caller | `f`, located at its call of the procedure that made the tail call | the same | as plain | the procedure that made the tail call too, located at its call of `emergency-exit` (g), (a) |

    Under both tortures every `exit` and `emergency-exit` has the frames on
    the Java stack only (b): `exit ?` and `<prompt>` for `exit`, its
    location as in the table. What differs from the same program without
    continuations, and why:
    - (a) `emergency-exit` runs in place in the frame that calls it (a
      primitive that returns a value, M5-09), and Truffle's exit exception
      isn't a Truffle exception, so the stack walk that fills its trace
      gives the first frame no location node and no bytecode index: that
      frame is listed with no line. An `exit` has the line, since the first
      frame is the prelude's `exit`, which is left out, and the next has its
      call node. The location, the exit's own node, is right. Recorded:
      calling `emergency-exit` as a procedure would give it a frame of its
      own (a follow-up, as it would show in the trace).
    - (b) An exit's trace is the Java stack's (M14-03, above).
    - (c) Fixed: `call/cc` and `guard`'s prompt (`%call-with-prompt`) are
      hand-written roots with no source, and so weren't internal: they
      showed as `call/cc ?` and `%call-with-prompt ?`, the second only
      outside torture. They are internal now.
    - (d) A primitive whose operation is in the frame (D1's intrinsics,
      `car` here) raises its error there, and when `raise` comes back with
      a capture (a `guard`'s handler always captures, and under torture or
      a spill any handler's call does), the frame is abandoned with no
      segment (`AbandonedFrame`): it can't be resumed in the middle of an
      expression, and `raise` never returns to it. So no continuation
      holds it, and when the error goes on from the reinstated frames,
      that frame isn't among them. A frame kept only for traces would be
      a kind of pending entry the driver never resumes, which every walk
      of a continuation's segments (resuming, copying, tools' entries and
      returns, spill logging) would have to skip. Recorded.
    - (e) A prelude frame running resumed shows in the embedder's trace
      (above, docs/upstream.md "Continuation roots are never internal");
      the launcher leaves it out by its source.
    - (f) Fixed: a library a program defines was kept as a datum, which
      dropped its source positions with the program's scopes, so its code
      had no location at all. It now keeps them (`Syntax.withoutScopes`).
    - (g) A primitive in tail position runs in place in the frame that
      called it (M5-09). An error leaves that frame for its caller, which
      raises it, but an exit happens where the primitive runs. Recorded,
      with (a)'s follow-up, which would also fix this.
- **Running out of memory (M14-08).** R7RS §1.3.2: *"an implementation may
  report a violation of an implementation restriction if it does not have
  enough storage to run a program, or if an arithmetic operation would
  produce an exact number that is too large for the implementation to
  represent"*, and *"implementations are encouraged to report violations of
  implementation restrictions"* (the phrase is "may report", not "must";
  §6.2.3 says the same of exact numbers and of an exact constant the
  implementation *"cannot represent as an exact number"*). Neither is a bug,
  so neither is an internal error (above). What each case gets depends on
  whether its size is known before anything is allocated:
  - *A size past a limit of the implementation is a Scheme error*, of kind
    `OTHER` (a read error from the reader), raised before allocating, which
    handlers see like the §6 audit's errors (D9): a vector, string or
    bytevector longer than a Java array can be (`Integer.MAX_VALUE - 8`:
    `make-vector`, `make-string`, `make-bytevector`, and the appends'
    totals, as before); and an exact number past BigInteger's range, 2^31
    bits or more. `expt` finds its result's size from the base's
    numerator and denominator before multiplying (at least (bits(x) − 1)·|e|
    + 1, and at least |e|·log2 |x| from x's top 53 bits), where `(expt 3
    1500000000)` squared its way toward BigInteger's internal error;
    `+`, `-`, `*`, `/` and `lcm` turn into the error the
    `ArithmeticException` BigInteger throws for such a result, and so do
    the comparisons, for the cross products of two rationals (M17-10). They
    multiply only when the numbers' signs and sizes don't tell: past the
    range, two rationals within a factor of 8 of each other are an error to
    compare, and any others compare. (`expt` shifts a base's power of two,
    M17-10, so `(expt 2 2147483640)` is immediate, and the tests start from
    it; it squared before, and `(expt 2 1100000000)` hadn't finished after
    120 s on this Mac.) And
    exact decimal notation whose power of ten is past the range
    (`#e1e-1000000000`, `#e1e1000000000`), read by the reader or by
    `string->number`, is the error, where BigInteger's `ArithmeticException`
    and BigDecimal's `NumberFormatException` (an exponent past an `int`)
    were internal errors with a Java stack trace. `string->number` raises
    instead of returning `#f`: the string is a number's valid notation, and
    §6.2.3 allows reporting it or an inexact value, which would lose it
    silently. Inexact notation is an infinity or a zero, as before.
  - *A heap that fills is the VM's `OutOfMemoryError`, and stays
    Truffle's.* Truffle turns it, as it does a `StackOverflowError`, into a
    `PolyglotException` whose `isResourceExhausted()` is true
    (`PolyglotException`'s Javadoc: *"if host runtime throws
    OutOfMemoryError or StackOverflowError, then they will be translated to
    a PolyglotException that return true for isResourceExhausted()"*): a
    guest exception, neither internal nor cancelled, with the error's
    message (HotSpot's `Java heap space`, or `failed reallocation of scalar
    replaced objects` from a deoptimization; the native image's
    `Garbage-collected heap size exceeded. Consider increasing the maximum
    Java heap size, for example with '-Xmx'.`). That is: a program that
    keeps what it allocates, a length an array can have but the heap can't
    hold (`(make-vector 100000000 0)` in 64 MB), a buffer that can't grow (a
    string port's), and a non-tail recursion without end, whose frames
    spill to the heap until it is full ("Stack-depth spill": Scheme's depth
    is bounded by the heap, never by the Java stack). As for the resource
    limits that cancel (above), it isn't a `SchemeError`, so no prompt runs
    Scheme code for it: no handler sees it and no after-thunk runs. The
    root prompt leaves the dynamic environment as it found it
    (`PromptRootNode`), and the frames that held the heap are gone with the
    call, so the context goes on: the REPL reads its next input, and an
    embedder's next call runs with the parameters and handlers of before.
  - *The launcher* prints `ERROR: out of memory: the heap is full
    (--vm.Xmx<size> sets its maximum)`, then the guest frames as for an
    uncaught error ("Stack traces", above; never a Java stack trace), and
    exits with the uncaught error's status, 70; the REPL prints them and
    goes on. The VM's message names the
    VM's own option (the native image's says `-Xmx`, which the native
    launcher takes as `--vm.Xmx`, D17) or the place the allocation failed,
    so the launcher's says what to do instead (M10-04's rule). It tells an
    out of memory from a stack overflow, both resource exhausted and not
    cancelled, by Truffle's message for the overflow, *"Resource exhausted:
    Stack overflow"* (the error has none).
  - *Nothing else prints.* The heap is full for every thread, and three
    other things printed in a run that filled it, //tests:memory's flake
    (heap-deep, 23 of 100 runs on this Mac under load, Buildkite #821 once):
    1. libgraal's Java stack trace, on standard output, when the heap fills
       while it handles a compilation's failure (docs/upstream.md, "A full
       heap during a libgraal compilation"), in 20 of the 100. It writes to
       HotSpot's console output (`tty`), which no Truffle or Graal option
       reaches; the JVM launcher sends that to standard error and turns it
       off unless asked for (D17, "The VM's output").
    2. `Exception in thread "TruffleCompilerThread-n"
       java.lang.OutOfMemoryError: Java heap space`, from the JVM's default
       handler of an uncaught exception, in 2: a compiler thread's
       allocation that failed (and `"scheme-warm-up"`'s, the warm-up's
       thread's, in 2 of 50 runs of `//tests:memory_launcher` on the
       executors). The launcher's default handler
       (`SchemeMain.prepareForAFullHeap`) lets a thread die of an
       `OutOfMemoryError` silently, as the program's error reports the full
       heap, and prints any other error as the JVM does; it is the
       process's, both launchers'. The program's thread catches its own
       (`EvaluationThread`), and an embedder's thread is the embedder's.
    3. `NoClassDefFoundError: Could not initialize class
       java.lang.StackTraceElement$HashedModules`, and the framework's
       `AbortException` with it, status 1, in 1: the full heap's exception
       was the run's first to build a stack trace, the class's initializer
       ran out of memory, and a class that fails to initialize can't be
       used again. The launcher builds a stack trace as it starts
       (`prepareForAFullHeap`), which initializes it.
  - *Under the sandbox* (D10): `UNTRUSTED`'s `sandbox.MaxHeapMemory` (what
    the context retains, a soft limit) cancels the context, which is then
    closed (`isCancelled()`). `ISOLATED`'s `engine.MaxIsolateMemory` is the
    isolate's heap, a hard limit: a program that fills it runs out of memory
    in the isolate as on the host's heap, resource exhausted and not
    cancelled, and the context goes on.
  - *Rejected:* turning the `OutOfMemoryError` into a Scheme error that
    handlers see, as GraalPy turns it into a `MemoryError` (its Bytecode DSL
    root's `interceptInternalException`, whose Javadoc suggests the same for
    a `StackOverflowError`). Any allocation can throw it: in a primitive half
    done, in the runtime's own structures (a spill's frames, a capture's
    segments, a class loading), as "Stack-depth spill" found of a
    `StackOverflowError` when it rejected catching one; a handler runs
    without unwinding (R7RS §6.11), so `with-exception-handler`'s would run
    on the full heap; and Truffle's resource exhausted is what an embedder
    already tests for. Rejected too: checking a length against the heap's
    free space before allocating (`Runtime.freeMemory()` is a guess until a
    collection, and allocations elsewhere change it), and a heap limit of
    the language's own (the VM's is `--vm.Xmx`, D17; the sandbox's above).
  - *Checked by:* `OutOfMemoryTest` (each size past a limit, as an error a
    handler catches; the heap's cases in a child JVM with a 64 MB heap: the
    embedder's exception, no handler or after-thunk run, the next call's
    dynamic environment and a deep recursion after it), `SandboxTest.Isolated`
    (the isolate's heap), and `//tests:memory` and `//tests:memory_native`
    (tests/memory's programs through each launcher under `--vm.Xmx64m`, as
    programs and as the REPL's input: a message and status 70, never a Java
    stack trace, and the REPL goes on).

### D9. Spec traps decided up front

- `equal?` must terminate on circular structures (R7RS §6.1). Use the
  union-find algorithm with a fast path for small trees (Adams & Dybvig).
- `write` uses datum labels for cycles, `write-shared` labels all shared
  structure, and `write-simple` uses no labels. `display` must also terminate
  on cycles.
- `list?` returns `#f` for circular lists (tortoise and hare).
- **Circular lists are not lists, and list procedures raise on them (M7-06).**
  R7RS §6.4: *"By definition, all lists have finite length and are
  terminated by the empty list"*, so passing a circular list where a list is
  expected is an error (§1.3.2: *"it is an error for a procedure to be
  passed an argument of a type that the procedure is not explicitly
  specified to handle ... Implementations may signal an error"*). We signal
  `"<who>: argument <n> is not a proper list"` with the list as the irritant (D8, "Messages"; which `write`
  prints with datum labels), instead of looping forever, from `length`,
  `reverse`, `list-copy`, `append` (all but the last argument),
  `list->vector`, `list->string`, `apply`, and `memq`, `memv`, `member`,
  `assq`, `assv` and `assoc` when the list doesn't hold the object (one that
  does is found as in any list). They check with Floyd's tortoise and hare
  in the walk itself (a pointer at half speed, which meets the walk only on
  a cycle), and `member`'s and `assoc`'s Scheme loop with a predicate with
  Brent's (a pair moved up after 1, 2, 4, ... steps), so a proper list costs
  one extra pointer move every other pair. `map` and `for-each` keep R7RS
  §6.10's rule: *"The lists can be circular, but it is an error if all of
  them are circular"*: they stop at the shortest list, and raise up front
  only when every list is circular. An improper list isn't a list either,
  so the same procedures raise the same error when their walk reaches a
  tail that is neither a pair nor `()` (the §6 audit's follow-up, below):
  `memq` and the rest when the object isn't found before it, and `map` and
  `for-each` when they stop, naming the first list whose tail it is (so
  `(map + '(1 2) '(10 20 30 . 40))` stops at the shorter list without
  reaching the improper tail, as chibi-scheme does). The check is the walk's
  last test, once a call, so a proper list costs nothing more. `list-tail`, `list-ref` and `list-set!`
  walk a bounded number of pairs and need no check; `equal?`, `write` and
  `display` already terminate (above).
- **Circular code is a syntax error.** R7RS §2.4: *"It is an error for a
  program or library to include circular references except in literals. In
  particular, it is an error for quasiquote (section 4.2.8) to contain
  them."* The expander walks code as a tree, so a form that contains itself
  would expand forever (as `(eval '#0=(car #0#) env)` did until the §4–5
  audit). `eval`'s datum, and every datum the reader makes with a datum
  label that refers into itself (program text, libraries, `include`d and
  `load`ed files), are checked first (`CircularCode`): a cycle that isn't
  inside a `(quote datum)` or a vector (self-evaluating, §4.1.2) is a syntax
  error. Inside `quasiquote` and `syntax-rules`, whose templates the
  expander walks, nothing may be circular. The forms are recognized by name
  before expansion, so a cycle handed to another macro is an error even if
  that macro would quote it (§2.4 allows cycles only in literals). Shared
  structure that isn't circular is fine. Data read by `read` is not checked.
- **§6's "it is an error" cases (the §6 audit).** Where a standard procedure
  is given what R7RS §6 calls an error, the primitive signals one when the
  check is cheap, and the R7RS errata decide what counts as an error:
  - `boolean=?` and `symbol=?` signal on non-booleans and non-symbols
    (errata 3 and 29: *"it is an error to apply boolean=? to
    non-booleans"*). `list-ref` signals when k isn't less than the length
    (erratum 20: *"(list-ref '(x) 1) is an error"*), as do `list-tail` past
    the end and `list-set!`.
  - So do a bad index, length or range (start after end), a byte outside
    0–255, a radix other than 2, 8, 10 or 16, a non-scalar value for
    `integer->char`, an argument of the wrong type, and mutating a literal
    string, vector, bytevector or pair (D1) or
    `symbol->string`'s result (§6.5); `exact` of an infinity or a NaN,
    `exact-integer-sqrt` of anything but a non-negative exact integer, and
    integer division (`floor/`, `truncate/`, `quotient`, `modulo`, ...) by
    any zero; `utf8->string` of invalid UTF-8 (§6.9: *"It is an error for
    bytevector to contain invalid UTF-8 byte sequences"*).
  - Since the audit's follow-up, also `/` with an exact zero divisor and an
    inexact argument (§6.2.6: *"It is an error if any argument of / other
    than the first is an exact zero"*): `(/ 5. 0)` raises `"/: division by
    zero"`, as `(/ 5 0)` did, where it gave IEEE's `+inf.0` (an inexact zero
    still divides as IEEE does: `(/ 5. 0.)` is `+inf.0`). The check is in the
    primitive (`Arithmetic.apply`); an exact zero is always the fixnum 0, so
    the typed `Div` operation's flonum path (M7-03), which takes two
    flonums, never sees one, and a site that divides flonums keeps only that
    specialization (`NumbersTest`). Larceny's `(/ 1.0 0)` and `(/ 0.0 0)`
    are listed exceptions for it. And `memq`, `memv`, `member`, `assq`,
    `assv`, `assoc`, `map` and `for-each` given an improper list (above),
    where they returned `#f` at the tail or stopped there, and took a
    non-list argument for an empty list.
  - Not signalled, on purpose: `(expt 0 z)` with a
    negative real part returns a number when z is inexact (`(expt 0 -1.)` is
    `0.0`; §6.2.6 allows *"either an error is signalled or an unspecified
    number is returned"*). `number->string` of
    `-0.0` in radix 2, 8 or 16, which no string reads back as (§6.2.7: *"It
    is an error if no possible result makes this expression true"*), is
    `"#i-0"`. A parameter object called with one argument sets its value to
    the converter's result, as chibi's and SRFI 39's do; R7RS's take none
    (§4.2.6).
- `exit` runs all outstanding after-thunks through `rewind`, then exits the
  context through Truffle. `emergency-exit` skips the after-thunks.
- **Exit statuses.** R7RS §6.14: *"If obj is #f, the exit procedure should
  communicate to the operating system that the program exited abnormally.
  Otherwise, exit should translate obj into an appropriate exit value for
  the operating system, if possible."* No argument and `#t` are 0, an exact
  integer from 0 to 255 is itself, and everything else is 1: `#f`, other
  objects, and exact integers outside 0–255, which a process status can't
  hold (POSIX keeps its low 8 bits, so `(exit 256)` would otherwise succeed
  with 0, and `(exit -1)` or `(exit 2³²)` would wrap). Embedders see the same
  status (`PolyglotException.getExitStatus()`, D13) as the process does.
  *Rejected:* 255 for out-of-range integers (it reads as a status the
  program chose; 1 is the generic failure `#f` already gives).
- `delay`, `delay-force` and `make-promise` use the space-safe reference
  implementation from §7.3. A promise is a type of its own (`SPromise`, D1;
  R7RS §3.2 doesn't list promises among the disjoint types, but nothing says
  a promise may be a pair, and one that is lets `car` and `set-car!` take
  it apart): its state, done and the value or not done and the thunk, is an
  object the promises of a forced `delay-force` chain share, so `force`
  (lazy.scm) loops in constant space. A promise forced again while it is
  being forced keeps the value of the forcing that completes first, and
  `make-promise` of a promise is that promise (§4.2.5).
- Unicode: use the JDK's tables. Character procedures use simple case
  mapping, string procedures use full case mapping (`(string-upcase "ß")` is
  `"SS"`), and everything uses `Locale.ROOT`, never the default locale.
- Floating-point output: shortest round-trip digits and always a decimal
  point (R7RS §6.2.7: *"the result contains a decimal point and is expressed
  using the minimum number of digits (exclusive of exponent and trailing
  zeroes) needed"*; the digits are the JDK 21+ `Double.toString`'s, or one
  where that is enough and the JDK writes two, as for `5.0e-324`), laid out
  as chibi-scheme does (C's `%g`: `1.5e-07`, `100.0`), except that a
  one-digit mantissa gets its `.0` (`1.0e+21`, where chibi writes `1e+21`),
  in R7RS syntax (`+inf.0`, `-inf.0`, `+nan.0`). Complex numbers print in
  rectangular form, `a+bi`.

### D10. Platform scope for v1

- **Single-threaded contexts.** `isThreadAccessAllowed` returns
  `singleThreaded`.
- **All I/O goes through `TruffleLanguage.Env`**: `TruffleFile` and the Env's
  streams, never `java.io` or `java.nio` directly. The one exception is
  SRFI 106's sockets, which the Env has no API for: JDK socket channels,
  only when `Env.isSocketIOAllowed()` (D21, "The maintainer's calls").
- **Standard output is buffered.** The console output port writes to a
  `BufferedOutputStream` (8 KB) over the Env's `out()`, not straight through:
  through, every `display` was a write to the stream, which the launcher's
  `System.out` passes on as a system call (printing a million short lines
  took 3.2 s to `/dev/null` and 6.3 s to a file, against 0.5 s buffered),
  and another stream could split a line of it (#195). The buffer is written
  out, and the Env's stream flushed (`SchemeContext.flushOutput`, which costs
  a field read when the buffer is empty):
  - when control goes back to the caller: as a program, a REPL input or an
    interop call leaves its root prompt (`PromptRootNode`,
    `InteropCallRootNode`), normally, with an error or with an exit or
    interrupt (so the launcher's error message comes after the output, and
    an embedder finds the output in its stream when `eval` or `execute`
    returns);
  - before a write to the console error port, so the two stay in order
    where they meet (a terminal, or `2>&1`);
  - before the console input port reads the Env's `in()` or asks what is
    available (`char-ready?`): it does only when its own buffer runs out,
    which is when a read may block, so a prompt shows before the program
    waits for its answer, and the REPL's output before its prompt;
  - on `flush-output-port`; on `exit` and `emergency-exit`, before
    `closeExited`. R7RS §6.14 says `emergency-exit` terminates *"without
    running any outstanding dynamic-wind after procedures"*, and says nothing
    of ports: writing out what the program wrote is what C's `exit` does,
    and the program can't tell the difference except by losing output;
  - when the context closes (`finalizeContext`), and when a pre-initialized
    context is patched (D17).

  The `scheme.BufferOutput` option (default true) turns it off: each write
  is then flushed at once, as before. The launcher turns it off when stdin
  and stdout are a terminal (the framework's `isTTY()`), unless the command
  line sets it, so a terminal sees partial lines (progress dots) at once;
  with stdout on a terminal but stdin redirected, output is buffered (Java
  can't tell stdout alone is a terminal without a native call). Standard
  error is never buffered. File output ports are buffered too, and written
  out at the same points (next item).
- **Open file ports are written out with standard output.** Output file
  ports, textual and binary, write to an 8 KB buffer over the
  `TruffleFile`'s stream (binary ones wrote each `write-u8` through until
  then: writing 10 MB with `write-u8` took 18 s, against 0.26 s buffered,
  and in 16-byte `write-bytevector`s 1.3 s, against 0.22 s). Input file
  ports read through an 8 KB buffer too: the textual one through a buffer
  of its own that it decodes UTF-8 from (M11-06, below;
  `TruffleFile.newBufferedReader`'s `BufferedReader` until then), the binary one through
  a `BufferedInputStream` over the file's stream, which until then it read
  once per byte (reading 10 MB took 4.3 s with `read-u8` and 4.1 s in
  4096-byte `read-bytevector`s, which read a byte at a time too, against
  0.26 s and 0.09 s buffered). The bulk reads, `read-bytevector`,
  `read-bytevector!` and `read-string`, copy from the buffer
  (`SPort.readBytes` and `readString`, `final` boundaries as in "Ports in
  compiled code"), where they called the port once per byte or character:
  10 MB in 4096-byte `read-bytevector`s takes 0.002 s once compiled, against
  0.038 s, and in 16-byte ones 0.008 s, against 0.040 s; `read-string` of a
  10 MB UTF-8 file in 4096-character chunks 0.044 s, against 0.073 s (#200's
  0.09 s included opening the file and summing every byte). `read-string`
  asks the reader for as many UTF-16 units as characters are still wanted,
  so it never reads past them, and pairs a high surrogate that ends a read
  with the low one after it. `read-line` finds the line ending in the
  buffer too (`SPort.readLine`, #216, after M10-05), where it read a
  character at a time: a file's port and the console's in their own buffer
  (M11-06 and M12-10, below; the console's was a `BufferedReader` with its
  own `readLine` until M12-10), each ending a line at LF, CR LF or a CR
  alone, and skipping the LF after a CR on the stream's next read when the
  buffer ends at the CR, so a CR typed at the console ends a line without
  waiting for the next character; a string
  port's reader in chunks of 128 to 8192 units, marked so that it goes back
  to the line's end. Each line goes straight into an `SString` (D1: one
  pass), and so does what `read-string` reads: the reader's units go into
  one `char[]`, counted as characters only when that could make `k` (so a
  whole file's are never counted), and that array becomes the string, with
  no `StringBuilder` or `String` between. A 10 MB file of 200,000 lines
  takes 0.037 s once compiled, against 0.079 s. `read-string` of a whole
  10 MB file takes 0.007 s when it is ASCII and 0.019 s when 10% of its
  lines are wide, so the string is too, against 0.0085 s and 0.031 s with a
  `StringBuilder` and a `String` between (#216, which took them from 0.020 s
  and 0.045 s); most of what was left of the wide one was the JDK's UTF-8
  decoder, which leaves its ASCII fast path at a buffer's first other byte,
  so M11-06 decodes it ourselves (below).
  `u8-ready?` on a file is still always `#t`: a read of a file never
  blocks, and at its end, where the stream's `available()` is 0, R7RS §6.13.2 says *"If port is at end of file, then
  u8-ready? returns #t"* (chibi-scheme answers `#f` there). The context
  tracks the file ports it opened, input and output (`OpenFiles`), and
  `flushOutput` writes out what the output ones hold wherever it writes out
  standard output: when control goes back to the caller (so after a program
  ends, normally or with an uncaught error), on `exit` and `emergency-exit`
  (Truffle calls `finalizeContext` after a hard exit too) and when the
  context closes, which also closes them all (`disposeContext`). A program
  that never closes a port loses none of its output, and an embedder or the
  REPL finds it in the file when the call returns; no port, input or
  output, holds its file's descriptor past the context (M10-05 tracks input
  ports too: until then one never closed kept its descriptor until it was
  collected). R7RS doesn't ask for this: §6.13.1 says only that `close-port`
  *"closes the resource associated with port, rendering the port incapable
  of delivering or accepting data"*, nothing of a port never closed, and
  §6.14's `exit` *"runs all outstanding dynamic-wind after procedures,
  terminates the running program, and communicates an exit value to the
  operating system"*, nothing of ports either. It is our choice, what C's
  `exit` does for its open streams; chibi-scheme writes them out at exit,
  after an error and at a program's end too (no differential test can
  show it: they compare standard output). Closing a collected port (below)
  is what §6.13.1 allows `call-with-port`: a port *"must not be closed
  automatically unless it is possible to prove that the port will never
  again be used for a read or write operation"*. An I/O error in these
  implicit flushes is ignored, as C's `exit` ignores one: `flush-output-port`
  and `close-port` raise it.
  - The ports are tracked through weak references, so tracking keeps none
    alive; each reference holds the port's buffered stream strongly
    instead. When the program drops a port without closing it, the
    collector queues its reference, and the next time the context opens a
    file port or flushes them, it writes out (an output port's) and closes
    that stream, on the context's thread. Closing a port stops tracking it. A program that opens
    10,000 files and drops them keeps only the ones not yet collected.
  - *Rejected:* `Env.registerOnDispose`, Truffle's hook for resources that
    live as long as the context: it closes them when the context is
    disposed, but holds them weakly, so a port collected before that loses
    its buffer, and it doesn't flush on return or on exit. A
    `java.lang.ref.Cleaner` that flushes a collected port's stream: it runs
    on the cleaner's thread, outside the context (D10: single-threaded), and
    would write through an embedder's file system from a thread it doesn't
    expect.
- **Textual input ports decode UTF-8 themselves (M11-06, M12-10).** A file's
  port, and the console's (M12-10, below),
  reads the stream's bytes into its own 8 KB buffer and decodes them straight
  into what D1 stores: Latin-1 bytes while every character is at most 255,
  code points from the first one above. `read-char` and `peek-char` decode
  one character from the buffer, and `read-string` and `read-line` decode a
  run of them into the string's own array, with no `char[]` or reader
  between. A sequence that a buffer's end cuts is completed from the next
  read. Malformed input is replaced exactly as the JDK's UTF-8 decoder
  replaces it (what the port did until then, through
  `TruffleFile.newBufferedReader`'s `InputStreamReader`): one U+FFFD for each
  malformed sequence, with the decoder's lengths (an encoded surrogate,
  `ED A0 80`, is one; a byte that can't start or continue a sequence is
  one; a sequence the file's end cuts is one). A string port keeps its
  `StringReader`. R7RS says nothing of encodings: this keeps
  what files read as and makes it faster. The JDK's decoder took its ASCII
  fast path only at the start of each buffer, so after a buffer's first
  other byte it went a byte at a time, and decoded into UTF-16 that the
  port copied again: decoding was 0.0115 s of `read-string`'s 0.017 s for a
  whole 10 MB file with 10% of its lines wide, against 0.002 s for an ASCII
  one (#220). Decoding that file into the string's arrays ourselves takes
  0.010 s, decoding included (host microbenchmark). Once compiled, reading
  #220's 10 MB files (opening and closing them included) takes, against
  the JDK's decoder: `read-string` of the whole wide file 0.011 s against
  0.020 s, of the whole ASCII one 0.004 s against 0.007 s; `read-line` to
  the end 0.016 s against 0.026 s (wide) and 0.009 s against 0.014 s
  (ASCII); `read-char` to the end 0.031 s against 0.063 s and 0.029 s
  against 0.055 s (interleaved A/B, 5 fresh JVMs each, the median of each
  JVM's later iterations, load 9-10). A line that ends in the buffer and is
  ASCII is found and copied with one scan; any other goes into an array
  with room for what the buffer can still make of it, so it grows only
  between buffers.
  - *Rejected:* `TruffleString` (`fromByteArray` in UTF-8, then
    `switchEncoding` to UTF-32 or a code point iterator). It replaces
    malformed input differently: three U+FFFD for an encoded surrogate where
    the JDK has one, and its iterator one for each byte of a sequence the
    end cuts; of 100,000 random byte strings of up to 7 bytes, 309 decode
    differently through `switchEncoding` and 9,893 through the iterator. A
    stream still needs its own handling of a sequence cut by a buffer's end,
    and the UTF-32 bytes still need copying into the `int[]`. In runtime
    code, behind the port's boundary, it was also slower: 0.019 s for the
    wide file against 0.010 s, and the same 0.003 s for the ASCII one (host
    microbenchmark, an 8 KB chunk at a time).
  - **Standard input (M12-10).** The console port decodes standard input
    the same way (`SPort.consoleInput`), where until then it went through
    the JDK's `InputStreamReader` and a `BufferedReader`, and replaces
    malformed input as they did. A read of a pipe or a terminal returns
    what has come, so the port must never wait for more than the read in
    hand needs: both ports read their stream only when the buffer has no
    byte left, and again only for the rest of a sequence that the buffer's
    end cuts (a file's port first asked for 4 bytes before decoding a
    character, which on a terminal would have waited for the next line).
    After a CR that ends a line at the buffer's end, the LF of a CR LF is
    skipped by the stream's next read, as `BufferedReader` skipped it, not
    at once, which would wait for the character after a line typed at a
    terminal. `char-ready?` is true when the buffer holds a character (a
    malformed sequence's U+FFFD included) or once the bytes the stream has
    without blocking (`available()`) complete one, which it reads into the
    buffer; the JDK's reader answered true for a sequence cut in its
    buffer too, whose `read-char` could block. With nothing buffered and
    nothing available it is `#f`, as it was (at the end of a pipe too,
    until M13-03: "The console's end", below). The
    console flushes standard output before each read of the stream, as
    before. Reading 10 MB piped into the launcher (#220's files, written
    to standard input by `cat`, 10 copies, each timed), against the JDK's
    reader, once compiled: on the JIT, `read-string` of a whole copy 0.019 s
    against 0.027 s (wide) and 0.011 s against 0.013 s (ASCII); `read-line`
    to its end 0.023 s against 0.037 s and 0.016 s against 0.022 s;
    `read-char` 0.070 s against 0.103 s and 0.068 s against 0.094 s
    (interleaved A/B, 5 fresh JVMs each, `-XX:AOTMode=off`, the median of
    each JVM's later copies, load 6.5-7.2). Through the native launcher:
    0.027 s against 0.043 s and 0.013 s against 0.021 s; 0.024 s against
    0.053 s and 0.017 s against 0.039 s; 0.089 s against 0.129 s and
    0.084 s against 0.118 s (load 9.4-9.7, a round above 10 left out).
  - **The console's end (M13-03).** Once a read of standard input has
    returned its end, the console port stays there: `char-ready?` is `#t`,
    and `read-char`, `peek-char`, `read-line` and `read-string` return the
    eof object without reading the stream again. Unless standard input is a
    terminal: the `scheme.InteractiveInput` option, which the launcher sets
    when stdin and stdout are a terminal (the framework's `isTTY()`, as for
    `scheme.BufferOutput`) unless the command line gives it. There Ctrl-D
    ends only the read that meets it: `char-ready?` is `#f` until more is
    typed, and the next read waits for it, as before. R7RS §6.13.2 (no
    erratum touches it): *"If char-ready? returns #t then the next
    read-char operation on the given port is guaranteed not to hang. If the
    port is at end of file then char-ready? returns #t"*, with the
    rationale *"If char-ready? were to return #f at end of file, a port at
    end of file would be indistinguishable from an interactive port that
    has no ready characters."* A pipe's end is final (every read after it
    returns the end at once), so `#t` there is what R7RS asks, and making
    the end sticky keeps that promise for any stream, an embedder's
    included, whose read after the end could block (`InputStream`'s
    contract makes -1 *"the end of the stream"*). A terminal's end isn't:
    after Ctrl-D the port is an interactive port with no ready characters,
    whose `#f` R7RS's rationale describes; `#t` there would let the next
    `read-char` wait, which R7RS rules out, unless the end were sticky
    there too.
    - What the others do, run with `ab` piped in, then at a terminal (a
      pty) with `ab`, Return and Ctrl-D typed, `char-ready?` asked, and a
      `peek-char` and `read-char` after it: chibi-scheme 0.12 answers `#f`
      at the pipe's end, even after `peek-char` has returned the eof
      object; Chez Scheme 10.4.1 answers `#t` at the pipe's end; Guile
      3.0.11 answers `#f` after `read-char` returned the end and `#t`
      after `peek-char` did, which is what this port did until M13-03 (it
      holds the eof object `peek-char` returned). At the terminal all three
      answer `#f` after Ctrl-D, and their next read waits for the next
      line. So this keeps the terminal's behaviour of all three and takes
      Chez's at a pipe's end.
    - Java can't ask whether standard input is readable without a native
      call: `available()` is 0 both at a pipe's end and while it waits for
      more. So the port knows its end only once a read has returned it,
      and before that `char-ready?` at the end of an empty pipe is `#f`
      (Chez: `#t`). Likewise, with stdin a terminal and stdout redirected
      the launcher can't tell (D10, "Standard output is buffered"), so
      there the end is sticky: after Ctrl-D the program reads no more,
      which is what C's stdio does everywhere. An embedder's stream is not
      a terminal unless it sets the option. File ports are unchanged: a
      file never blocks, so they are always ready.
    - *Rejected:* the end sticky everywhere, as C's stdio makes it (C17
      7.21.7.1: `fgetc` returns EOF while the stream's end-of-file
      indicator is set; glibc since 2.28): at a terminal a program could
      read nothing after one Ctrl-D, and the REPL, which reads its lines
      through the same port, would end when a `(read-line)` typed at it
      met Ctrl-D. `#t` once a read has returned the end, with each later
      read going to the stream again: at a terminal, the `read-char` after
      that `#t` waits. Telling a terminal from the stream itself: the
      launcher hands the context `System.in`, and nothing in Truffle's
      `Env` says what the stream is.
  - A `read-string` of more than a buffer from a stream whose
    `available()` says less than what is left (a pipe's, or 0 from an
    embedder's file system that doesn't implement it) starts with room for
    what it says, at least a buffer, doubles its array as it fills it, and
    trims it at the end. Reading a whole 10 MB file that way takes 0.0097 s
    against 0.0077 s when `available()` says what is left (wide), and
    0.0037 s against 0.0030 s (ASCII) (host microbenchmark, `available()`
    0 or at most 64 KB: the same). Recorded as is: such a stream says
    nothing that could size the array ahead, and the copies cost 2 ms in
    10 MB.
- **Ports in compiled code.** The I/O primitives' compiled code sees a port
  it can't know the class of (it comes from a parameter or an argument), so
  nothing it calls on `SPort` is virtual: a port's direction and kind are
  `final` fields, and each operation (`write`, `flush`, `read-char`, ...) is
  a `final` method behind a `@TruffleBoundary`, since it is I/O, which calls
  the kind of port's own implementation as runtime code. Its virtual
  `isInput`, `isBinary` and operations were calls partial evaluation can't
  inline, a performance warning each (30 in ecraven's `scheme`), and a
  runtime call for each check (#208: ecraven's `cat` and `wc` take 0.84 and
  0.83 times as long). *Rejected:* DSL specializations on the four port
  classes: the operation is behind a boundary either way, and the checks
  fold as field reads.
- **Interop for embedders (M6-02).** Scheme values answer Truffle's
  `InteropLibrary` as what they are, each with the language `scheme`, its
  `write` syntax as display string (`Value.toString()`), and a meta object:
  - Numbers: fixnums and flonums are `long` and `double`. A bignum is a
    number that fits in a `BigInteger` (never a `long`: it would have been
    demoted, D1), and in a `double` or `float` only when the conversion is
    exact. An exact rational is a number that fits in no integer type, and
    in a `double` or `float` only when exact (`1/2` yes, `1/3` no: Java reads
    it as a string). A non-real complex number is not an interop number
    (interop's numbers are real); its display string is `1+2i`.
  - Strings, and characters as one-character strings (`asString` copies).
    Symbols are not strings: their name is their display string, so a
    symbol never turns into a string by crossing and back. Booleans are
    `boolean`.
  - Vectors and bytevectors are arrays (bytevector elements are integers
    0–255); literal ones are read-only (R7RS §3.4). Zero or several values
    are a read-only array. Lists are iterables (`hasIterator`), walked lazily
    up to the first non-pair; `'()` is null *and* an empty iterable, the
    unspecified value is null. A pair that doesn't start a proper list (its
    cdr chain ends in an atom other than `'()`, or is circular) is also an
    object with the members `car` and `cdr` (`hasMembers` *and*
    `hasIterator`), so Java sees an improper list's last cdr, which the
    iterator leaves out. A proper list's pairs have no members: an object
    with members converts to a `Map` where the host asks for an `Object`
    (polyglot prefers members to iterators), and a list must stay an
    `Iterable` there. `hasMembers` walks the cdr chain each time interop asks
    (Floyd's cycle detection; nothing is cached on `SPair`, and `set-cdr!`
    can change the answer). The members are writable, as `set-car!` and
    `set-cdr!` write them, except a literal's pair's, which are read-only
    (D1). Records are objects with their fields as
    read-only members.
  - Procedures are executables. Each `execute` runs the procedure under a
    root prompt of its own, as a program or REPL input runs (D6), so tail
    calls, captures and depth spills stay inside. A continuation captured
    during one call is delimited by that call's prompt: invoked during a
    later call (from Java or from Scheme), it runs the rest of the call that
    captured it, and the later call returns what that rest returns, as with
    REPL inputs. Segments are immutable (copied on resume), so any number of
    such re-entries leave both calls intact. A wrong number of arguments is
    a Scheme error, not an interop `ArityException`, so primitives,
    variadic procedures and `case-lambda` behave alike.
  - Meta objects are R7RS §3.2's disjoint types, named as their predicates
    without `?` (`boolean`, `number`, `char`, `string`, `symbol`, `pair`,
    `null`, `vector`, `bytevector`, `procedure`, `port`, `eof-object`), plus
    `error-object`, `environment`, `promise`, `record-type`,
    `unspecified` and `values`; a record's meta object is its record type. `long`, `double`
    and `boolean` get theirs, and their Scheme display strings (`#t`,
    `+inf.0`), through `getLanguageView`.
  - Errors and exit: an error a call doesn't handle surfaces as a
    `PolyglotException` guest error whose message is the error object's
    message and irritants (or `uncaught exception: <obj>` for a raised
    non-condition), after the after-thunks it skips (D8, M7-06); `exit`
    surfaces as an exit with its status, after the after-thunks (D9). Either
    way, the dynamic environment (parameters, handlers, winders) is the
    caller's again afterwards.
  - **The guest object is the raised object (M7-06).** R7RS §6.11: `raise`
    *"raises an exception by invoking the current exception handler on
    obj"*, any object, and `error` raises *"a newly allocated
    implementation-defined object which encapsulates the information
    provided by message, as well as any objs, known as the irritants"*. So
    `PolyglotException.getGuestObject()` is that object: the exception
    (`SchemeError`) answers the exception messages itself and delegates
    every other interop message to it (`delegateTo`, as GraalJS's thrown
    values do), so it is an exception and also, say, the number 42 or the
    symbol `boom`. An error object (from `error`, a primitive, or a syntax
    error) has its `message` and `irritants` as read-only members, what
    `error-object-message` and `error-object-irritants` return, and its meta
    object is `error-object`. Passed back into Scheme, it is the raised
    object itself (`eq?` to it), so a Scheme procedure can examine it. Its
    guest stack trace is the exception's: `PolyglotException`'s frames, and
    to other languages the interop array Truffle makes of the same frames
    (D8, "Errors as Truffle exceptions").
  - **Values from outside** (arguments, array elements, bindings) become the
    one Scheme representation of each: interop's integers are exact
    integers, floats and doubles flonums, a `char` a character, a string a
    fresh mutable string, and foreign numbers, strings and booleans (a host
    `BigInteger`) likewise. Anything else, Java `null` included, stays a
    **foreign value**: Scheme can store it, return it (Java gets the same
    object back) and compare it with `eq?`, `eqv?` and `equal?` (identity),
    `write` shows it as `#<foreign ...>`, and every type predicate is false,
    so a primitive given one raises a Scheme error (D8); calling one is a
    "not a procedure" error unless it is executable, and then a call of it
    (D20).
  - **A foreign value's identity is interop's.** Truffle wraps a Java
    object or a proxy afresh at each crossing, and `java-type` gets a new
    value of its class at each lookup. So a foreign value that has identity
    (`InteropLibrary.hasIdentity`) is the same Scheme object each time it
    comes in: the context keeps the first value of each identity it sees,
    in a table keyed on interop's `isIdentical` with `identityHashCode` as
    its hash, and hands that one out again (M17-17). That covers Java
    objects, Java's `null`, proxies (the same `ProxyObject`, or other
    `Proxy`, is the same Scheme object), classes from `java-type`, a Java
    method read as a member (the same method of the same object), and
    another language's objects, which mostly come in as themselves anyway.
    It covers the host's objects, proxies and classes in a polyglot isolate
    too (`ISOLATED`, `UNTRUSTED`), where they are handles with no Java
    object on the isolate's side, since interop answers for the handles.
    A class and its static members (`(foreign-ref c "static")`, and back
    with `"class"`) wrap the same Java object, but interop tells them
    apart, so they are two Scheme objects, each the same every time. With
    one Scheme object per identity, `eq?`, `eqv?` and `equal?` (Java's `==`
    on a foreign value), `memq` and `assq`, and the `eq?` and `eqv?` hash
    tables, which hash a foreign value by its `System.identityHashCode`
    (D21), all agree. The table holds its values weakly: a value Scheme has
    dropped is collected with what it wraps, and a later crossing gets a
    new one, which nothing can tell. It is the context's
    (`SchemeContext`), so two contexts of one engine each have their own,
    and nothing of one context reaches another through it. A value without
    identity (one whose language doesn't answer `isIdentical`) comes in as
    interop hands it, and two of them are `eq?` only when they are the same
    Java object. `equals` and a language's own
    equality play no part. Rejected: one wrapper per Java object, keyed on
    `asHostObject` (until M17-17). It saw only what `isHostObject` answers
    for, so the same proxy passed twice and two `(java-type
    "java.lang.String")` were not `eq?`; it gave a class and its static
    view one wrapper, whichever came first, so `of` wasn't a member of
    `(foreign-ref c "static")` for `java.util.List`'s class; and it had no
    key for a host object in a polyglot isolate (`HeapIsolationException`).
  - `context.getBindings("scheme")` (`getScope`) is the interaction
    environment (D15): its bound variables, imported or defined, are members;
    syntactic keywords are not, and `%`-names are readable but not listed.
    `putMember` is `(define name value)` there: it defines, redefines, or
    shadows an import as the REPL would; a keyword can't be redefined that
    way. Programs (D15) keep their own top level and don't appear in it.
  - Without `(graalvm polyglot)` (D20), Scheme code does not reach into
    other languages or the host, so no host frame sits between two Scheme
    frames (D5): a call from Java is the outermost prompt. With it, a call
    from foreign code is a callback, whose prompt delimits what it captures
    (D20, "Continuations across foreign frames").
- **Sandboxing.** The language declares `SandboxPolicy.UNTRUSTED`, the
  strictest (`Registration.sandbox`; `CONSTRAINED` from #226 until M11-11),
  and so do the options an embedder sets (`scheme.LibraryPath`,
  `scheme.BufferOutput`, `scheme.StackSize`; `scheme.PreludeImage` up to
  `ISOLATED`, below; not `scheme.SpillDepth`, for tests): everything it
  reaches of the host goes through the Env (the rules above), `exit` is
  Truffle's (D9), and Scheme reaches no host object except through
  `(graalvm polyglot)` (D20), whose procedures reach only the languages,
  bindings, classes and values the embedder gives the context (its
  permitted languages, polyglot access, class filter and `HostAccess`, as
  each policy restricts them). Until #226 a
  `CONSTRAINED` context couldn't use it at all. `ISOLATED` and `UNTRUSTED`
  run it in a polyglot isolate, `//:scheme_isolate` (below). Truffle's
  limits work as GraalVM documents them (statements, CPU time, output size,
  stack frames, heap, threads, interrupt and cancel); `sandbox.MaxASTDepth`
  isn't enforced on Bytecode DSL roots (docs/upstream.md) but under
  `UNTRUSTED`, where we work around it (below).
  docs/graalvm-configuration.md has the audit; `SandboxTest` the checks.
  - *`sandbox.MaxStackFrames` counts the program's frames, on the Java stack
    or on the heap.* The limit is on the program's stack depth, so a frame
    counts while the program will return to it: the frames on the Java
    stack, and the frames a prompt driver holds pending, those of a spill
    ("Stack-depth spill") or of a continuation the program goes on with. A
    continuation the program only keeps (in a variable) doesn't count until
    it is invoked, and then all its frames do. A tail call adds nothing: its
    caller's frame has returned (AGENTS.md rule 5).
  - *How Truffle counts.* The sandbox instrument counts, per thread, the
    enter and return events of `RootTag` nodes (25.5's
    `SandboxInstrument.FrameCounterNode`, attached with
    `SourceSectionFilter.newBuilder().tagIs(RootTag.class)`, which includes
    internal code). It doesn't override `onYield` and `onResume`, so
    `ExecutionEventNode`'s defaults apply: *"Delegates to
    `onReturnValue`"* and *"Delegates to `onEnter`"*. The Bytecode DSL reports
    a yield and a resume for every tag around each `@Yield`, the implicit
    root tag included (the generated `tag.yieldNull` and `tag.resume`
    instructions, `doEmitTagYieldNull` and `doEmitTagResume` in the
    builder), so a Scheme frame that suspends leaves the count and comes back
    when it is resumed: balanced, with no drift (measured: the deepest
    recursion a limit allows is the same after 1,000 re-entries of a
    continuation). That is Truffle's model of a yield, a generator's frame
    is off the stack until resumed; but it left every spilled frame out, so
    once a recursion spilled it never reached the limit (#228: with
    `scheme.SpillDepth=20`, a limit of 40 let a recursion of any depth run).
  - *What the drivers add.* Each prompt driver has a `PendingFramesNode`:
    tagged `RootTag`, with an internal source section, so the tools that leave
    out internal code (the debugger, the CPU sampler and tracer, coverage)
    never see it. A driver reports an enter of it for each suspended frame
    that joins its pending list (from a capture, a spill, a re-entered
    continuation, a reinstated composable one), and a return for each that
    leaves it: resumed (the frame then reports its own resume), dropped (an
    escape, an abort, a full continuation that replaces the current one, an
    error unwinding through it) or passed on to an outer prompt's driver,
    which enters it there. A suspended frame's yield and the driver's enter
    cancel out, as do the driver's return and the frame's resume, so the
    count is the program's depth. Whatever a driver holds when it returns or
    throws, it drops (a `finally`): an exception that leaves the driver,
    such as an interrupt, takes its frames off the count.
  - *Cost.* The node is wrapped only when an instrument binds `RootTag` nodes
    in internal code (the sandbox's frame and AST depth limits); until then
    the driver's check of its child folds away in compiled code, and is an
    `instanceof` in the interpreter: without the limit, the launcher ran a
    recursion a million deep (five times a round) and a `ctak` with a
    continuation 100 frames deep re-entered 20,000 times as fast as before,
    interleaved, within noise (348 to 354 ms and 76 to 82 ms, against 349
    to 356 and 74 to 79), and `bench-check` passed. Under the limit, each
    frame a recursion spills costs an enter and a return more (that recursion
    took 650 ms instead of 354), re-entering a full continuation a call per
    frame of it, and dropping the current one a call per frame, where without
    it both are O(1).
  - *Considered:* reporting enter and return on the suspended frame's own
    root tag (every instrument would see the procedure entered twice:
    coverage's counts, the debugger's stepping); leaving the yield and resume
    events out for a spill (the Bytecode DSL emits them for every yield, to
    every instrument); and counting Java frames only, as before
    (#228), with `sandbox.MaxHeapMemory` bounding deep recursion instead
    (memory isn't depth: the limit bounded nothing once a recursion spilled,
    and a runaway recursion ran until the heap limit).
- **`ISOLATED` and `UNTRUSTED`: the polyglot isolate library (M11-11).**
  Both policies run the guest in a polyglot isolate, a native image of the
  language with its own heap, collector and JIT, which the host's Truffle
  loads as a shared library (`engine.SpawnIsolate`, preset by both). We
  build that library, and a jar that carries it, as GraalVM builds its own
  languages' `-isolate` artifacts; nothing is published (as for
  `scheme.jar`, docs/embedding.md "The jars").
  - *What the policies ask* (25.5's `SandboxPolicy` Javadoc, the
    [Sandboxing](https://www.graalvm.org/latest/security-guide/sandboxing/)
    guide). `ISOLATED`: everything `CONSTRAINED` asks, the isolate,
    `engine.MaxIsolateMemory` (the isolate's heap, a hard limit),
    `sandbox.MaxCPUTime`, and host access with method scoping
    (`HostAccess.ISOLATED`). `UNTRUSTED` adds a redirected `in`,
    `sandbox.MaxHeapMemory` (what the context retains, a soft limit),
    `sandbox.MaxASTDepth`, `sandbox.MaxThreads`,
    `sandbox.MaxOutputStreamSize` and `sandbox.MaxErrorStreamSize`, and
    `engine.UntrustedCodeMitigation=software`, which it presets: the host
    creates the isolate with constant blinding, Spectre barriers (masked
    memory accesses on x86-64) and randomly offset compiled code
    (`PolyglotIsolateHostSupport.createIsolateArguments`). Each policy also
    needs the language, and every option an embedder sets, declared for it
    (`Registration.sandbox`, `Option.sandbox`).
  - *All of it is in GraalVM CE 25.5, as pinned.* sdk/CHANGELOG.md, 25.1.3:
    *"`SandboxPolicy.ISOLATED` and `SandboxPolicy.UNTRUSTED` are now
    supported in GraalVM Community Edition."* and *"Isolated `Engine` and
    `Context` are now available in GraalVM Community Edition"*. The host
    side is in `truffle-api` (`com.oracle.truffle.polyglot.isolate`, which
    `requires static org.graalvm.nativebridge`, a jar we already pin and
    that `scheme` already requires); the guest side is native-image's
    `com.oracle.svm.truffle.PolyglotIsolateGuestFeature`, in CE's
    `lib/truffle/builder/truffle-runtime-svm.jar` (the `truffle-svm` macro,
    which `truffle-runtime`'s `native-image.properties` enables); the
    mitigations are the open compiler's (`ConstantBlindingPhase`,
    `SpectrePHTBarriers`, `AMD64MemoryMaskingAndFencing`). So M11-11 needs
    no new Maven artifact, no version change and no change to the flake.
    Oracle GraalVM only, and not taken: `-H:+ProtectionKeys`, which mx adds
    to an isolate library only for Oracle GraalVM (hardware memory
    protection, `engine.MemoryProtection` and
    `UntrustedCodeMitigation=hardware`, Linux only), Oracle's compiler
    optimizations, and Oracle's `-isolate` artifacts (of its own languages).
    `--//:native_graalvm=oracle` could build ours with Oracle's
    native-image, as it does //:scheme-native; nothing needs it.
  - *Measured, with a prototype* (this Mac, the language declared
    `UNTRUSTED`, the library given by the experimental
    `engine.IsolateLibrary`, a host with Truffle's jars but not
    `scheme.jar`): the library is 47 MB and took 37 s and 3.1 GB to build.
    An `ISOLATED` context (256 MB, 5 s) ran `(+ 1 2)`, a recursion 100,000
    deep (spilled, design.md "Continuations"), a compiled 10-million
    iteration loop in 20 ms, `call/cc` out of a `dynamic-wind`, and output
    to the host's stream; an endless loop was cancelled at 5,006 ms. The
    first context took 573 ms to build (the isolate, the context and the
    prelude restored from its image, D13), later ones 1 to 2 ms. Under
    `UNTRUSTED` (`MaxThreads=1`, `MaxHeapMemory=64MB`), the same recursion
    and a 50-million iteration loop ran (132 and 134 ms), a list growing without
    end was cancelled at the heap limit, and `MaxASTDepth=10` didn't stop
    40 nested additions until the change below.
  - *How it is built: as mx builds a language's isolate*
    (`truffle/mx.truffle/mx_truffle.py`, `PolyglotIsolateProject` and
    `register_polyglot_isolate_distributions`, at the 25.5 tag), by the
    rule `polyglot_isolate` (bazel/java_module.bzl), beside //:scheme-native's
    `native_library` (D17), as `bazel-bin/scheme_isolate.jar`:
    1. `libpolyglotisolate.{so,dylib}`: native-image `--shared` of the
       `scheme` module, with `org.graalvm.truffle.runtime` and
       `org.graalvm.nativebridge` added, and mx's options:
       `--features=com.oracle.svm.truffle.PolyglotIsolateGuestFeature`,
       `-H:APIFunctionPrefix=truffle_isolate_`, `-H:+CopyLanguageResources`
       and `-H:-InitializeVM` (the host initializes the isolate). Runtime
       options stay parsed: the feature refuses `-H:-ParseRuntimeOptions`,
       since the host passes `MaxIsolateMemory` and the mitigations as
       isolate arguments. The module path is a list of jars: given as a
       directory, native-image reads no jar's `native-image.properties`, so
       the `truffle-svm` macro, and with it the feature, is missing
       (measured: *"User-enabled Feature ... class not found"*). The build
       enforces the bound on runtime-compiled methods as `native_library`
       does (D17, "Runtime-compiled methods"): the isolate has 2,922 on
       Linux x86-64 (at M15-03), under the same 3,300.
    2. A jar, the module `scheme.isolate`, that holds the library as an
       optional internal resource of the engine, as mx's
       `polyglot_isolate_resource.template` does: `IsolateResource`
       (src/isolate), an `InternalResource`, and a subclass of it for the
       target platform with `@InternalResource.Id(value =
       "scheme-isolate-<os>-<arch>", componentId = "engine", optional =
       true)` and `@PolyglotIsolateLanguages(value = "scheme", os = ...,
       cpuArchitecture = ...)`, whose provider the Truffle DSL processor
       generates (one subclass per platform, since the annotation's values
       are constants; the jar holds the target's only), and the library under
       `META-INF/resources/engine/scheme-isolate-<os>-<arch>/libvm/` with the
       `sha256` and `files` lists `InternalResource.Env` reads (the
       library's digest, which names the version unpacked, and a
       `Properties` of path and permissions). Truffle finds
       it as an `InternalResourceProvider` service
       (`PolyglotIsolateHostSupport.computeAvailablePolyglotIsolateResources`),
       unpacks it to its resource cache on first use (the user's cache
       directory, or `polyglot.engine.userResourceCache`), and spawns an
       isolate of it for a context that permits `scheme` under `ISOLATED`
       or `UNTRUSTED`, or with `spawnIsolate(true)` under any policy. It is
       built for the target platform only, as an `-isolate-<platform>`
       artifact holds one platform's library.
    3. `bazel-bin/scheme_isolate_jars/`, the host's module path:
       `polyglot`, `truffle-api`, `nativebridge` and the SDK jars they use,
       `truffle-runtime` and `truffle-compiler` (the host's own runtime; the
       guest's is in the library), and that jar, but not `scheme.jar`: the
       language runs only in the isolate. docs/embedding.md shows the
       command.
    - *Rejected:* `engine.IsolateLibrary=<path>` for embedders: it is
      experimental (it needs `allowExperimentalOptions`, and Truffle's own
      message says *"for testing purposes only"*); the tests may use it. A
      language home with `lib/libschemevm` in it (`HomeFinder`'s other
      lookup): a GraalVM home's layout, which we don't ship, and
      `libschemevm` is already the native launcher's library (D17).
      Publishing `scheme-isolate-community` artifacts: publishing is
      deferred, as for `scheme.jar`.
    - *Built only when named*, like //:scheme-native: the library is a
      native-image build of the whole language, redone for every change to
      it (2 min 35 s on an executor for Linux, about 1 min 50 s on this Mac;
      about 49 MB), and native images stay out of CI (D11, "The isolate tests
      stay local too"). So the tests that
      run contexts in the isolate are a target of their own, tagged
      `manual`: `//tests:unit_isolate_SandboxTest` (`SandboxTest.Isolated`,
      a nested class JUnit runs only when it is named, with
      `scheme_isolate.jar` on the module path and a resource cache in the
      test's temporary directory), run before a PR that touches the sandbox
      or the native-image configuration, and `//tests:readme_native` runs
      docs/embedding.md's sample. CI compiles them with the other tests'
      sources (the lint tests).
    - *Not provided:* `engine.IsolateMode=external` (experimental), which
      needs GraalVM's isolate launcher executable: mx copies it into each
      `-isolate` jar from `NATIVEBRIDGE_LAUNCHER_RESOURCES`, which isn't
      published (`"maven": False` in sdk's suite.py), so we would build it
      from source; an embedder can still name one with
      `engine.IsolateLauncher`. An embedder whose own application is a
      native image (Truffle then reads internal resources at its build time)
      is untested.
  - *A pre-initialized context in the isolate (M12-11).* The library is
    built with `-Dpolyglot.image-build-time.PreinitializeContexts=scheme`,
    as `//:scheme-native` is (D17, "A pre-initialized context"): native-image
    creates a context at build time, with the standard libraries restored
    from the prelude image, and Truffle's own mechanism hands it to the
    first context of each isolate. The guest builds its engine through the
    same `PolyglotImpl.buildEngine` as a host does (25.5's
    `GuestPolyglotIsolateServices.buildEngine`), so a context with a bound
    engine (`Context.newBuilder`, no explicit `Engine`) takes the image's
    pre-initialized engine, and Truffle calls `SchemeLanguage.patchContext`
    with the run's Env, as in the native launcher; nothing else changed.
    And since every context spawns an isolate of its own, from a fresh
    copy of the image heap, each one gets a pre-initialized context, not
    just the process's first. Everything that patch rebinds comes from the
    run: `SandboxTest.Isolated` checks, in one isolate after another, the
    embedder's file system and `scheme.LibraryPath` (a library and a file
    read from a zip file's), environment variables, command line, standard
    input, output and error, and `scheme.BufferOutput` (a write per call
    unbuffered, two when buffered), and that Truffle logged the patch;
    under `UNTRUSTED`, that the patched context materializes the guest's
    tags (`sandbox.MaxASTDepth` refuses deep nesting) and reads the
    redirected input; and that a context with `scheme.PreludeImage=false`
    declines the patch and gets a new context, which expands the standard
    libraries. Without the option, the two tests that look for the patch
    fail.
    - *Measured* on this Mac (Apple M3 Max, 1-minute load 3.0 to 4.7):
      a host JVM with `scheme_isolate_jars` creates three `ISOLATED`
      contexts in turn, each built, initialized (`Context.initialize`) and
      given `(display (map ...))`; the median of 21 JVMs per library,
      interleaved, with Truffle's resource cache already unpacked, and of 7
      with an empty one. Milliseconds:

      | | Without | With |
      |---|---:|---:|
      | First context: build (spawns the isolate) | 178 | 178 |
      | First context: initialize | 3.2 | 0.7 |
      | First context in all (and its first `eval`) | 186 | 184 |
      | Second and third: initialize | 2.2, 2.0 | 0.0, 0.0 |
      | Second and third in all | 4.0, 3.2 | 2.0, 1.3 |
      | First context, empty resource cache | 844 (initialize 6.0) | 841 (0.8) |

      So the 0.6–0.8 s that #263 saw is not the context: it is the
      first use of a library on a machine, which unpacks the 50 MB
      library into the resource cache and loads it for the first time
      (about 650 ms here), once per library version; after that, the
      first context's 180 ms are almost all the host JVM's polyglot
      start-up and the isolate's spawn, which pre-initialization doesn't
      touch. It takes away the context's own share, about 2.5 ms a
      context: later contexts start in half the time. The library
      grows from 49.5 MB to 50.5 MB (49,489,800 to 50,546,600 bytes).
  - *The language declares `UNTRUSTED`*, and so do the options an embedder
    sets (`scheme.LibraryPath`, `scheme.BufferOutput`, `scheme.StackSize`),
    but `scheme.PreludeImage`, `ISOLATED` (below): the stricter policies take
    away nothing the language uses. It reaches the host only through the Env (its streams,
    which the host redirects, and its file system, which the embedder
    gives), reaches no host object but through `(graalvm polyglot)`,
    within the policy's `HostAccess` (D20, "Permissions and the sandbox"),
    and enters the context on one thread
    only; the stack probe (`StackBudget`) is a thread that never enters it,
    and `MaxThreads=1` let a recursion that spills run (measured above).
    The constant options for tests and the build (`scheme.Torture`,
    `scheme.PreludeImageFile`, `scheme.PreludeImageWrite`; D17, "Constant
    options") stay `CONSTRAINED`: the isolate's are fixed when the library
    is built (off, none), so a host process that sets one as
    `-Dpolyglot.scheme.<name>` can't change them there, and Truffle refuses
    the stricter context instead, naming the option (measured: with
    `-Dpolyglot.scheme.Torture=shared`, or even `=off`, docs/embedding.md's
    `UNTRUSTED` sample fails with *"The option scheme.Torture can only be
    used up to the CONSTRAINED sandbox policy"*; with
    `-Dpolyglot.scheme.PreludeImage=false`, the same for `ISOLATED`). The
    isolate tests' JVM sets none.
  - *The limits.* Truffle's sandbox instrument enforces every limit, in the
    isolate as on the host; ours are its inputs: statements (D13's tags),
    stack frames (`PendingFramesNode`, above), and AST depth, below.
    `sandbox.MaxHeapMemory` counts what the context retains, which includes
    the frames a deep recursion has spilled to the heap: a recursion a
    million deep exceeded 64 MB. The tests check each limit `UNTRUSTED`
    requires, under it.
  - *`sandbox.MaxASTDepth` under `UNTRUSTED`.* The sandbox measures a root's
    depth by walking its child nodes, and a Bytecode DSL root holds only
    the tags some instrument asked for, so the limit isn't enforced
    (docs/upstream.md, "MaxASTDepth on Bytecode DSL roots"); `UNTRUSTED`
    requires it set. So when the context's policy is `UNTRUSTED`
    (`Env.getSandboxPolicy()`), the compiler builds its roots with
    `BytecodeConfig.COMPLETE` instead of `WITH_SOURCE`: every tag the
    language provides is materialized as the root is built, the walk sees
    the expression tags nested as the code is, and the limit is enforced
    (measured: 40 nested additions under `MaxASTDepth=10` were refused,
    *"AST depth limit of 10 nodes exceeded. AST depth: 43."*, and 6 ran).
    The depth is per root: a lambda's body is a root of its own. The
    prelude, restored from its image (D13), keeps its configuration: it is
    the language's code, not the guest's. So `scheme.PreludeImage` can't be
    set under `UNTRUSTED` (its `sandbox` is `ISOLATED`): expanded instead,
    the standard libraries would be compiled with their tags, and a limit
    the guest's code meets could stop `map`. Under the other policies,
    where the limit is optional, it stays unenforced: the language can't
    tell whether it is set (an instrument's options aren't the language's),
    and materializing every tag would cost every sandboxed context.
    (`SchemeContext.materializesTags`, `ProgramCompiler.generate`.)
    - *Cost*, under `UNTRUSTED` only, measured on this Mac with the library
      built both ways, three contexts each: compiled code is the same
      (`(fib 27)` took 21 ms and `(tak 18 12 6)` 2 ms either way, the best of
      15), and the interpreter is slower until then, where the tag
      instructions run: defining `fib` and `tak` and the first `(fib 20)`
      took 12 ms against 5 (21 against 15 in the first context).
    - When `UpstreamAstDepthTest` fails after a Truffle upgrade, the bug is
      fixed and this goes.
- **Threads** come in through a threads decision that a later milestone
  takes first; until then contexts stay single-threaded (above), and D21's
  threads group (SRFI 18, 21, 120, 216, 230, and 226's thread libraries)
  waits for it. **SRFIs** are in scope since D21: every final SRFI, as
  `(srfi N)` libraries. (Scheme-side access to other languages and the
  host was out of scope until D20.) Avoid reflection and dynamic class
  loading: the native launcher (D17) is built without any reflection
  configuration.
- **Deferred from v1, and since done:** escape-only `call/cc` (M5-04),
  Fixing Letrec (M5-05, D2), vector storage strategies (M5-06, D1), and the
  Static Object Model for records (M7-04, D1).

### D11. Build and tooling

- **Bazel builds and tests everything** (`MODULE.bazel`, Bazel 9 with
  bzlmod, `.bazelversion`; "Bazel 9", below). Each build step and test is cached on its
  inputs, so a change reruns only what depends on it.
- **Remote-first.** Actions and tests execute on BuildBuddy's Linux x86_64
  executors, with their shared cache, from CI and from a laptop alike
  (`--config=remote`, the default; `--config=local` offline). Builds target
  the machine Bazel runs on, so `bazel-bin/` and `bazel run` work on a Mac,
  while their actions run remotely (Java runs on the exec platform's
  GraalVM); tests target the executors' platform. Everything an action runs
  comes from Bazel (the pinned GraalVM, rules_python's Python, chibi-scheme
  built from source), plus a shell and a C toolchain from the executor image
  (`toolchains_buildbuddy`). Which machine runs an action is its execution
  platform's choice ("Platforms and C and C++ toolchains", below): a C or C++
  action for a macOS target runs on this Mac. The actions that set their
  own requirement are the AOT cache's training for a non-Linux target and
  the copy of that target's JDK it is trained with (`no-remote`, D17 "The
  AOT cache"), since the cache names the paths it was made with and the
  modification times it found there.
  - *An output directory per platform (M12-09).* Bazel names an output
    directory after `--cpu`, the host's unless given, which `--platforms`
    doesn't change. So until M12-09 a build or test for the executors'
    Linux wrote to this Mac's `bazel-out/darwin_arm64-fastbuild`, at the
    same paths as this Mac's own: the Linux `bazel/jdk/` or `scheme-native`
    replaced this Mac's, and with `--remote_download_toplevel` (a test's
    inputs stay remote) left nothing there; after `bazel test //...`,
    `bazel-bin/scheme` was the Linux launcher (the tests build `//...`) and
    ended in a Python traceback, `Exec format error`, and after a test of
    less, its JDK was gone and it ended in another, `No such file or
    directory`. Now `--experimental_platform_in_output_dir=yes` names the
    directory after the target platform (9's default, `auto`, does that for
    the exec configuration alone, "Bazel 9", below), and
    `--experimental_override_platform_cpu_name` names our two platforms
    after their CPUs, `k8` and `darwin_arm64`, as a host of each names its
    own (`.bazelrc`): a build for this Mac, for its host platform or for
    `//bazel/platforms:macos_arm64` (the Mac's native tests), stays in
    `darwin_arm64-fastbuild`, and a build or test for the executors' Linux
    goes to `k8-fastbuild`, from this Mac as from CI or a Linux host. The
    exec configurations' directories follow, `k8-opt-exec` and
    `darwin_arm64-opt-exec`.
    - *Measured* (this Mac, the M3 Max at a 1-minute load of 4–7, remote
      execution; `bazel build //:scheme` and `bazel test
      //tests:launcher_vm //:scheme` alternated, 3 rounds each way, then a
      change to one Java source, a method added to the reader's `Syntax`,
      followed by the build, the test and the build again, 2–3 runs each way):

      | | One directory | One per platform |
      |---|---:|---:|
      | `bazel build //:scheme` after the test | 5.6–6.0 s: the JDK copied and the AOT cache trained again, here | 1.2–1.3 s, nothing run |
      | The test after the build | 6.0–8.0 s, 2 actions from the remote cache | 1.3–1.4 s, nothing run |
      | After the change: the build | 16–20 s, 7 actions remotely | 17–19 s, the same |
      | Then the test | 36–50 s, 3 actions remotely | 63–74 s, 10: the changed modules compiled again for Linux |
      | Then the build again | 5.4–5.8 s | 1.3 s |
      | `bazel-bin` after the test | `darwin_arm64-fastbuild/bin`, the Linux launcher in it | `k8-fastbuild/bin` |

    - *What it gains.* Neither platform's files replace the other's, so a
      switch reruns nothing (this Mac's JDK copy and AOT cache, which
      can't come from the remote cache, and `scheme-native` stay); and
      this Mac's Linux builds and tests share their cache keys with CI's.
      Every action built for Linux names its output directory in its
      command line, which was `darwin_arm64-fastbuild` from this Mac and
      `k8-fastbuild` from CI, so neither reused the other's results: here,
      `bazel test --cpu=k8` of three tests at a `main` this Mac had already
      tested gave CI's results instead of its own (`launcher_vm` passed in
      31.1 s, where it had in 19.4 s). Now a PR's CI build reuses the
      tests its author ran before pushing, and a test here after a pull
      reuses CI's.
    - *What it costs.* A change is compiled twice when this Mac both builds
      and tests it, for its own directory and for the tests' (the test's
      extra 25 s above), on the executors, where the two shared one
      compile. Path mapping (`--experimental_output_paths=strip`) would let
      the Java actions of both share a key; it isn't tried here. Both flags
      are experimental. And the first build with them reran what the exec
      configuration builds, its directories renamed: `bazel build
      //:scheme` ran 40 actions remotely. The tests, keyed on their
      inputs' contents, found CI's results: the first `bazel test //...`
      with them (M12-09's change) executed 8 of its 733 tests, those the
      change touched, and 332 actions, in 132 s.
    - *Where `bazel-bin` points.* At the last command's directory, as it
      always did: after `bazel test`, at `k8-fastbuild/bin`, whose
      `scheme` is the Linux launcher. So `bazel-bin/scheme` (a shell
      script in front of the Python launcher) first checks that it runs on
      the platform it was built for (`uname`) and that its JDK is there,
      and otherwise exits with one line, the command to run (`bazel build
      //:scheme`) and a status of 1, before any Python starts
      (`//tests:launcher`); `bazel build //:scheme` is then the 1.2 s
      above. `bazel-bin/scheme-native` isn't in the Linux directory after a
      test (nothing in `//...` builds it), and `bazel build
      //:scheme-native` brings this Mac's back, rerunning nothing
      (docs/usage.md).
    - *Rejected:* one directory with that check alone: the check is needed
      either way, and switching costs the reruns above and CI's cache.
      Each platform's own name (the flag without the overrides,
      `linux_x86_64-fastbuild` and `macos_arm64-fastbuild`): a Linux host's
      build (its host platform, `k8`) and its tests would be compiled into
      two directories, and so would this Mac's build and its native tests.
      `--experimental_convenience_symlinks=ignore` for `bazel test`, so
      that `bazel-bin` stays this Mac's: `bazel-testlogs` would stay too,
      at the last build's. A `--symlink_prefix` for tests: it renames
      `bazel-testlogs`, which the docs name.
  `bazel test //...` is the whole pre-PR check; the repository's other
  commands are `bazel run //:r7rs -- <command>` (`tests/harness/main.py`).
- **Released GraalVM, pinned by Bazel.** The JDK that compiles, runs the
  tools and runs the tests is GraalVM CE 25.6, downloaded at a pinned sha256
  (`bazel/graalvm.bzl`; the archives the dev shell's GraalVM is built from,
  "Nix" below), and its Graal compiler is the JIT. Truffle comes from Maven
  Central (`rules_jvm_external`, locked in `maven_install.json`) at
  **exactly** that version (25.6.5.1): one `TRUFFLE_VERSION` in
  `MODULE.bazel` picks both, and `//tests:versions` checks the JDK's
  `release` file against the lock file.
- **Upgrading** is made only by a task that says so (AGENTS.md "Never"):
  add the release to `bazel/graalvm.bzl` (GraalVM CE's archives, Oracle
  GraalVM's for `--//:native_graalvm=oracle`, and the release's source tag
  and its `launcher.cc`'s sha256 for the native launcher, D17), bump
  `TRUFFLE_VERSION`, `bazel run @jvm//:pin` (`REPIN=1` when the artifacts
  change), and move the dev shell's JDK (`flake.nix`, "Nix" below)
  together. The repository rule fails, naming what to add, when any of them
  is missing for the version. "GraalVM 25.6", below, is the first upgrade.
- **Modules.** `java_module_jar` (`bazel/java_module.bzl`) builds the
  `scheme`, `scheme.launcher` and `scheme.test` modules, and everything runs
  with Truffle on the module path, as embedders run it.
  - *They export nothing to embedders (M11-08).* GraalVM's module migration
    guide (step 9): *"If the language or instrument does not expose any
    API, it is recommended to keep the module as encapsulated as possible
    and avoid exporting any packages"*, and *"In the case of internal APIs
    that are exclusively utilized by known modules, it is advised to use
    qualified exports"*, as the SimpleLanguage's `module-info.java` exports
    its packages `to org.graalvm.sl.test`. Every package of `scheme` is
    exported only `to scheme.test` (the unit tests' modules), and
    `scheme.launcher` only `to org.graalvm.launcher, scheme.test`: the native
    launcher's `AbstractLanguageLauncher.runLauncher` makes `SchemeMain` by
    reflection, and without the export `bazel-bin/scheme-native` stops with
    *"IllegalAccessException: class
    org.graalvm.launcher.AbstractLanguageLauncher (in module
    org.graalvm.launcher) cannot access class scheme.launcher.SchemeMain"*
    (GraalJS's launcher exports `com.oracle.truffle.js.shell to
    org.graalvm.launcher` the same way). Nothing else needs one: the
    language is found as a `TruffleLanguageProvider` service, the JVM
    launcher runs `-m scheme.launcher/...`, and the native image's
    configuration (build-time initialization, D17) has no reflection.
  - *But one class.* The Static Object Model (records, M7-04) defines the
    classes it generates, subclasses of `SRecord` implementing
    `SRecord.Factory`, with `ClassLoader.defineClass` in class loaders of
    its own (`GeneratorClassLoaders`), so they are in those loaders'
    unnamed modules, which no qualified export can name: with
    `scheme.runtime.value` exported only `to scheme.test`, the first
    `define-record-type` failed with *"superclass access check failed: class
    com.oracle.truffle.api.staticobject.GeneratedStaticObject$$1 (in unnamed
    module @...) cannot access class scheme.runtime.value.SRecord (in module
    scheme) because module scheme does not export scheme.runtime.value to
    unnamed module"*. Espresso, the model's main user, exports its static
    objects' package to everyone for the same reason (`suite.py`:
    `"com.oracle.truffle.espresso.runtime.staticobject",  # Workaround
    GR-48132`). So `SRecord` (with its `Factory`) is alone in a package,
    `scheme.runtime.staticobject`, the one exported to everyone: an embedder
    can name that class and nothing else, and can't get a record as one
    (polyglot values are never host objects). Rejected: exporting
    `scheme.runtime.value` to everyone (two dozen value classes as an API);
    `opens` (open packages are accessible at run time anyway, and more);
    exporting to the generated classes' modules with `Module.addExports` at
    run time (the model's class loaders are internal to Truffle, and a class
    must be defined in one before its module can be named).
  - `//tests:module_exports` (a lint test) reads the built jars'
    descriptors and fails on an open module, an unqualified `opens` or an
    unqualified `exports` but `scheme.runtime.staticobject`, and on any
    class in that package but `SRecord`'s.
- **Nix** (`flake.nix`) provides the dev shell: `bazel` (bazelisk), Python,
  `gh`, chibi-scheme and a GraalVM JDK for running and embedding outside
  Bazel. The JDK is the release Bazel pins, from the same archives at the
  same sha256s: nixpkgs' `graalvmPackages.graalvm-ce` while nixpkgs has the
  release, and otherwise the archives themselves (`fetchurl`), unpacked by
  the function nixpkgs builds its graalvm-ce with
  (`graalvmPackages.buildGraalvm`), with nixpkgs left where it is ("GraalVM
  25.6", below). Bazel doesn't need it: it pins its own JDK and Python, and builds
  the differential tests' chibi-scheme from the pinned source of the same
  release (`bazel/chibi.bzl`, with `make` and the C compiler of the
  platform the target's C toolchain runs on), so
  every action can run on another machine. `nix develop .#bench`
  adds the other R7RS implementations for the comparative benchmark report;
  CI's steps use `nix develop .#ci`, which has only `bazel`.
- **Nix packages (decided in M14-13).** The flake's packages `scheme` (the
  launcher on the JVM, `bazel-bin/scheme`'s) and `scheme-native` (the
  native launcher, `bazel-bin/scheme-native`'s) are built in Nix's sandbox
  **without Bazel**: `nix/scheme.nix` repeats Bazel's few steps on the
  flake's GraalVM, which is the release `bazel/graalvm.bzl` pins, from the
  same archives. The maintainer's call (2026-11-21): the flake's package
  outputs only (`nix build`, `nix run`, `nix profile add`), with no CI step
  or release pipeline.
  - *The steps.* Each Maven jar is a fixed-output `fetchurl` of the URL and
    sha256 in `maven_install.json`, the lock file Bazel's rules_jvm_external
    reads, at evaluation time: the packages have no hash of their own to
    update when the lock file moves. `javac` compiles the six libraries of
    the two modules in their BUILD files' order, with the Truffle DSL's
    processors where Bazel runs them; the prelude image is written as
    `//:prelude` writes it; `bazel/ModuleJar.java` makes `scheme.jar` and
    `scheme.launcher.jar` from the libraries' jars; and the AOT cache is
    trained by the script Bazel's action runs too (`bazel/aot-cache.sh`), on
    the store paths the launcher runs from, whose modification time the store
    fixes at 1, so the cache and its stamp stay valid where they are
    installed. The launcher is `bazel-bin/scheme`'s Python launcher
    (`tests/harness/scheme.py`) with a manifest naming those paths.
    `scheme-native` is native-image's shared library with `//:schemevm`'s
    options, and the pinned release's `launcher.cc` (its tag, at
    `bazel/graalvm.bzl`'s sha256) compiled with `//:scheme-native`'s flags by
    the C++ compiler of Nix's stdenv. native-image is the release's
    (`lib/svm/bin/native-image`), not nixpkgs' wrapper of it, which on Linux
    adds glibc's static libraries to `-H:CLibraryPath`: 25.6's native-image
    wants a symbol manifest beside each static library there, and stopped
    with *"Missing static library symbol manifest
    .../glibc-2.44-57-static/lib/libutil.a.symbols"*. The wrapper's `-E`
    options, which pass stdenv's `NIX_` variables to the image builder for
    the C compiler's wrapper, are kept. The builds set `user.home` to the
    build's directory: Java takes it from the password database, where the
    sandbox's user has none to write, and Truffle unpacks its attach library
    under it (without it, the prelude image's run fell back to the
    interpreter-only runtime and stopped at `engine.Compilation`, and on macOS
    native-image stopped with *"Failed to create the optimized Truffle
    runtime"*): with `JAVA_TOOL_OPTIONS`, and for native-image's builder,
    whose JVM gets neither that nor the rest of the environment, with `-J`.
  - *What keeps it Bazel's build.* What the steps take from the BUILD files
    is data, in `nix/packages.json`: the GraalVM archives and `launcher.cc`,
    the processors, each module path's Maven artifacts, each library's
    sources, resources and processor, the module descriptors and the native
    image's options. `//tests:nix`, a lint test, compares each with
    `bazel/graalvm.bzl`, `MODULE.bazel`'s `TRUFFLE_VERSION` and the BUILD
    files (read as Python syntax), and `flake.nix` takes its GraalVM from
    there and pins no sha256 of its own: a change to the Bazel build that the
    packages would miss fails `bazel test //...`, though CI runs no Nix. Not
    compared: javac's lint options (lint is Bazel's: the packages' javac
    reports warnings and fails only on errors) and `native_library`'s fixed
    native-image options, which `nix/scheme.nix` repeats.
  - *Checked.* `nix flake check` runs docs/usage.md's Nix blocks (`<!--
    readme: run nix -->`, which `//tests:readme` skips) with `nix` a shim
    that runs the packages, and a section of chibi-scheme's suite through
    each launcher, every test passing. Checked (2026-11-26) on this Mac
    (aarch64-darwin), and for aarch64-linux and x86_64-linux in `nixos/nix`
    containers with Nix's sandbox on (x86-64 under emulation: its native image
    took 12 to 19 minutes, aarch64's 2); Determinate's Linux builder on this
    Mac failed to start then (*"Failed to fetch Native Linux Builder guest
    store paths"*).
  - *Rejected: Bazel inside the derivation*, with its repositories fetched
    by a fixed-output derivation (`bazel vendor`, or nixpkgs'
    `buildBazelPackage`). It would build exactly what `bazel build` does,
    but in the sandbox: (1) bazelisk can't download Bazel, and nixpkgs'
    Bazel 9 follows its own schedule, not `.bazelversion`'s (9.2.0 against
    9.3.2 when this was decided; both 9.3.3 since #344 and the move to
    9.3.3, by chance); (2) the repositories'
    derivation needs a sha256 per platform, updated by hand on every change
    to `MODULE.bazel` or the lock files, with no CI to say when one is stale,
    and it is only as stable as the vendored trees' bytes; (3) on Linux the
    programs Bazel downloads are linked for an FHS system's loader, which the
    sandbox lacks: GraalVM's `java` from the pinned aarch64 archive, run in
    the sandbox, fails with *"cannot execute: required file not found"*
    (there is no `/lib` or `/lib64`), and rules_python's Python and the Java
    toolchain's prebuilt tools would too, so each needs patching or an
    override with Nix's; (4) on macOS the repository's C++ toolchain is
    `apple_support`'s Xcode one, which a sandboxed build doesn't have.
    *Wrapping Bazel's output* (`bazel-bin` as an input, `--impure`): not
    reproducible, and not buildable from the flake alone. nixpkgs'
    `buildGraalvmNativeImage`: it runs `native-image -jar` on a jar, and the
    native launcher is a shared library from a module path behind GraalVM's
    thin launcher (D17, "VM options").
- **Other versions** (the `bazel_dep`s, `.bazelversion`, the Maven
  artifacts other than GraalVM's, chibi-scheme's source, rules_python's
  Python) move to a new release only once it is at least two weeks old, a
  margin against a broken or compromised release (a release already in use
  isn't stepped back from), and updating them is an ordinary change;
  `bazel mod graph` prints no "root module requires" warning.
  Bazel is on 9 ("Bazel 9", below). The lint tools
  stay at the versions GraalVM's mx uses (Checkstyle 10.21.0, SpotBugs
  4.9.8, ECJ 3.46.0) and the formatter at Eclipse 4.36's, since a newer one
  reformats or re-flags code with nothing to gain; JUnit is 4.13.2, JUnit
  4's last release.
- **CI runs only what runs on every commit**, on Buildkite
  (`.buildkite/pipeline.yml`, hosted `linux-small` agents, the Nix
  `.#ci` shell): the lint tests and the other tests. The required check is the
  build (`buildkite/truffle-scheme`); the pipeline says which steps can
  fail it. Conformance is a test per suite section and mode (interpreted,
  compiled, under torture and owned torture), which passes when every test of the section
  passes but the suite's listed exceptions, and those fail; docs/plan.md's
  status block is what they check, and the per-section table is a report
  of their results.
  Benchmarks, the threshold check (`bench/thresholds.json`, measured on the
  maintainer's Mac) and the native image are local commands, by the
  maintainer's choice.
  - *The isolate tests stay local too (M12-11).*
    `//tests:unit_isolate_SandboxTest` and `//tests:unit_isolate_PolyglotTest`
    run contexts in `//:scheme_isolate`'s polyglot isolate (D10, "ISOLATED
    and UNTRUSTED"), a native-image build of the whole language that every
    change to `src/` redoes. Measured at `111e167`: the library took 103 s
    on an executor (Linux x86-64, not cached; 2 min 35 s at M11-11), and the
    whole invocation 139 s, against about 1 min 50 s on this Mac; with the
    library cached, the two tests ran in 1.2 and 1.9 s (3.5 s in all). A
    CI build of a change to the language would take those 2 minutes on its
    critical path, as `//:scheme-native` would. So they stay `manual`, local
    commands like the native launcher's tests (`//tests:readme_native`,
    `//tests:conformance_native`), run before a PR that touches the sandbox,
    `(graalvm polyglot)` or the native-image configuration (AGENTS.md
    "Commands"), and there is no manual or scheduled CI step for them: CI
    runs only what runs on every commit. Running them in CI is the
    maintainer's call to change.
- **Measured** when Bazel replaced mx (same commit; Apple M3 Max, 16 cores,
  shared with other builds at load 15–25; GitHub's `ubuntu-26.04` runners,
  CI's until Buildkite replaced GitHub Actions in #113):

  | | mx | Bazel |
  |---|---:|---:|
  | Local, from clean (downloads cached) | 7.2 min | 5.7 min (110 s build + 234 s tests) |
  | Local, again with no change | 6.7 min | 1 s |
  | Local, after a code change in `src/builtins` | 6.7 min | 4.3 min (178 of 202 tests rerun) |
  | Local, after editing `docs/plan.md` or one `tests/diff` program | 6.7 min | 1 s (1 or 3 tests rerun) |
  | CI, no cache | 4.9 min on 7 runners (17 runner-min) | 10.3 min on 2 runners (13.7 runner-min) |
  | CI, cache from an earlier run of the same change | same | 1.7 min (all cached) |

- **Bazel 9** (9.3.1, from 8.8.2, then 9.3.2, now 9.3.3; the maintainer: *"any gains from
  upgrading to bazel 9? if so, lets go ahead and do that"*). 9.3.1 was the
  newest 9.x at least two weeks old (9.3.2, 2026-11-05, wasn't yet).
  - *What it took.* No Starlark: the repository already loaded every rule
    from `rules_cc`, `rules_java` and `rules_python`, which 9 requires (its
    native rules are gone and nothing is autoloaded), and had no
    `WORKSPACE`. Every `bazel_dep` resolves at the version it pins, with
    no newer one needing 9 (none declares a `bazel_compatibility` above
    7.4), and protobuf was already at 33.4, 9's minimum; the lock file
    moves only with 9's own built-in dependencies. `.bazelrc` lost five
    flags: `--experimental_remote_merkle_tree_cache` and
    `--noexperimental_split_xml_generation`, which 9 removed;
    `--incompatible_strict_action_env` and `--nolegacy_external_runfiles`,
    its defaults; and `--use_target_platform_for_tests`, which it
    deprecates for its default test toolchain ("Platforms and C and C++
    toolchains", below).
  - *Measured* (the commit before the change, `2645a43`, in fresh output
    bases; the M3 Max, shared with other agents' builds, every run started
    at a 1-minute load under 10, interleaved where there are several; remote
    execution on BuildBuddy):

    | | Bazel 8.8.2 | Bazel 9.3.1 |
    |---|---:|---:|
    | Loading and analysis, new server (`build --nobuild //...`, 3 runs) | 7.0–7.2 s, 23–28 s CPU, 404–455 MB peak heap | 4.5–5.7 s, 14–16 s CPU, 287–329 MB |
    | `bazel test //...` in a new output base (a new worktree), all cached | 21.6–23.1 s (2 runs) | 23.6–24.3 s (2 runs) |
    | Repositories fetched in it (summed over parallel fetches) | 14–15 s | 1–2 s |
    | Heap after GC, after it | 138–153 MB | 97–98 MB |
    | `bazel build //...`, cold, every action executed remotely (1 run) | 152 s, 631 MB peak | 143 s, 570 MB |
    | Then `bazel test //...`, all 725 tests executed remotely (1 run) | 141 s, 728 spawns, executors' wall 3,077 s, 1,058 MB peak | 127 s, 1,453 spawns, 2,714 s, 995 MB |
    | `bazel test //...` all cached, new server / no change | 5.4 s / 1.7 s | 6.3 s / 1.7 s |

    The gains: analysis a third faster on half the CPU and a quarter less
    heap; the reworked Merkle trees (subtrees of runfiles and tree
    artifacts cached across builds, bazelbuild/bazel#25650), which ran
    the tests faster with twice the spawns; and the repository contents
    cache, which shares the fetched repositories (four GraalVM JDKs, the
    Maven jars) among all output bases on a machine, so a new worktree
    extracts nothing. With `--remote_download_toplevel`, 9.3 also reruns
    just the action that made an input BuildBuddy evicted
    (`--rewind_lost_inputs`, on by default), where 8 restarted the whole
    invocation (`--experimental_remote_cache_eviction_retries`). The cold build is chibi-scheme's
    critical path either way.
  - *What it cost, and test.xml now.* 9 removed test-setup.sh's in-action
    XML, so each test that doesn't write `$XML_OUTPUT_FILE` itself had a
    second spawn again, the one #124 removed: twice the remote spawns
    when tests run, and about 730 more cache lookups when they're cached.
    So our tests write it themselves, and Bazel skips the spawn when the
    file exists: `junit_test` runs JUnit through `XmlRunner`
    (tests/driver/scheme/driver/junit, on the class path beside the
    test's modules), a `RunListener` that writes a test case per method
    with its failure, error or skip (JUnit 4 has no XML reporter, and the
    JUnit Platform's console launcher would be a new library); a
    `java_driver_test`'s script writes one test case for the target, a
    program, spec case, conformance section or lint check, failed with
    the driver's exit status, as Bazel's generated XML does; the Python
    tests (`harness_test`, `fuzz_smoke`) run their script through
    tests/harness/run_test.py, which does the same. A test that dies
    before writing it (a timeout, a crashed JVM) still gets Bazel's.
    Measured on `bazel test //...` (the same machine, one run each):

    | | Bazel's test.xml (729 tests) | The tests' own (732 tests) |
    |---|---:|---:|
    | Every test executed remotely (`--nocache_test_results --noremote_accept_cached`) | 1,458 remote spawns (`TestRunner` spawns in the execution log: 1,458, 730 of them generate-xml.sh) | 732 (732, none) |
    | All cached, a new output base | 1,868 remote cache hits | 1,144 |

    BuildBuddy's test view reads the test action's test.xml, now the
    tests' own: a `junit_test`'s lists its methods. And the one output
    directory for both platforms stayed: 9's
    `--experimental_platform_in_output_dir=Auto` renamed only the exec
    configuration's directory (`linux_x86_64-opt-exec`); `=yes` renames
    the target's too ("An output directory per platform", above). 9.3.1 also
    discards its record of executed actions when the remote endpoints
    change between commands (9.3.0's bazelbuild/bazel#30986), so a
    `--config=local` command and the next remote one check their actions
    against the cache again; 9.3.2 reverts it as over-eager
    (bazelbuild/bazel#32254), and is the next version once two weeks old.
  - *9.3.2* (2026-11-05, taken 2026-11-21, the newest 9.x two weeks old;
    9.3.3 came out 2026-11-19). A patch release with two changes, no flag
    or Starlark change for us: it reverts 9.3.0's discarding of executed
    actions when the remote endpoints change (above), so a `--config=local`
    command no longer costs the next remote one its record of what ran;
    and it fixes an occasional hang while fetching an external repository
    (bazelbuild/bazel#32159). apple_support (2.12.0) and rules_cc (0.2.28)
    moved with it, both two weeks old; the other modules and the Maven
    artifacts stay: JUnit 4.13.2 is 4's last; hamcrest-core 1.3 is the
    version it declares, and hamcrest-core 2.x and 3.0 are empty stubs
    that depend on another artifact, `org.hamcrest:hamcrest`, a new
    library for nothing; the lint tools stay at GraalVM's ("Other
    versions", above).
  - *9.3.3* (2026-11-19, taken 2026-12-07, two weeks old from 2026-12-03).
    A patch release with one change: the JDK embedded in Bazel moves to
    25.0.5.1 for CVE-2026-114938 (bazelbuild/bazel#32792). That JDK runs
    only Bazel's own server; javac, the tests and the tools run on the
    GraalVM toolchains (`--java_runtime_version` and
    `--tool_java_runtime_version`, .bazelrc), so nothing else changes:
    no flag, no Starlark, and `MODULE.bazel.lock` stays as it was. The
    modules stay: their newer releases (apple_support 2.13.0, rules_cc
    0.2.29, rules_python 2.5.2, rules_java 10.0.0) came out on 2026-12-01
    to 2026-12-03, under two weeks ago.

- **GraalVM 25.6** (25.6.5.1, released 2026-11-24, taken 2026-11-25 at the
  maintainer's request; GraalVM's releases are pinned by this section, not
  by "Other versions"' two weeks). `bazel/graalvm.bzl` has the CE and Oracle
  archives of 25.6.5.1 for the three platforms (Oracle's sha256s are of the
  archives as downloaded that day, as for 25.5); the thin launcher's
  `launcher.cc` is byte for byte 25.5's (the same sha256 at the new tag).
  `TRUFFLE_VERSION` moved, and the repin changed the eighteen artifacts'
  versions and digests and nothing else (no artifact came or went).
  - *The dev shell.* nixpkgs had no 25.6: on 2026-11-25 its `master` still
    ships graalvm-ce 25.5.5.0.3 (its `hashes.nix`, updated 2026-11-08), so
    no nixpkgs revision could move with the rest. `flake.nix` builds the
    release instead: the CE archives at the sha256s `bazel/graalvm.bzl`
    pins, through `graalvmPackages.buildGraalvm`, the function nixpkgs'
    graalvm-ce is itself (`buildGraalvm { src = fetchurl ...; version =
    ...; }`), so the shell's JDK is unpacked and patched exactly as
    nixpkgs' would be, and `flake.lock` doesn't move. `nix develop -c java
    -version` prints *"GraalVM CE 25.6.5.1+2.1"*. Rejected: waiting for
    nixpkgs (the shell's JDK and Bazel's would differ meanwhile, against
    "they move together"); a nixpkgs bump (none has 25.6); an
    `overrideAttrs` of nixpkgs' graalvm-ce (its `src` and `version` come
    from its `hashes.nix` inside the package's function, so an override
    would replace them piecemeal, where calling the builder passes them).
    When nixpkgs ships 25.6 (or later), the flake goes back to
    `pkgs.graalvmPackages.graalvm-ce` with a nixpkgs bump.
  - *What 25.6 changed for us* (its release notes and the changelogs of
    `truffle`, `substratevm`, `sdk`, `compiler` and `tools` at the
    `graal-25.6.5.1` tag; the last three have no 25.6 section):
    - *Splitting moved to the caller's compilation* (GR-79412, the one
      change marked breaking). A target marked as needing a split is now
      cloned when a root that calls it directly is prepared for a root
      compilation, not when the call runs in the interpreter, and that
      preparation is then rejected once, so the copies run and profile
      first (`splitting/Splitting.md` at the tag). On-stack replacement
      doesn't prepare the root, so a call site in a root that runs once and
      is compiled only by OSR, such as a program's top-level loop, splits
      nothing any more; nor does a tail call that the site's trampoline
      performs for a callee in such a root (a tail call is made by the
      caller's site, "Calls and tail calls"). `CallSiteTest`,
      `TailCallCacheTest` and `StableWarmupTest`, which check that a
      megamorphic site's procedure is split for each caller, called the
      callers from a top-level loop, and saw no split; they now call them
      from a procedure the loop calls, which is compiled, and split as
      before (every site of `map` and `for-each`, `twice` for each of its
      callers, and still not with up to four). The Bytecode DSL's roots
      list the operations' cached nodes for the scan themselves
      (`visitCloneableNodes`, generated), so a `Call`'s call node and its
      trampoline's are found; our other roots keep their call nodes as
      children. `RootNode.cloneUninitialized` now runs without an entered
      context: none of our roots overrides it, and `SchemeRootNode`'s
      `prepareForCompilation` reads only its own fields.
    - *`@ReportPolymorphism` on an operation compiles* (GR-81207,
      oracle/graal#14871, docs/upstream.md's former section): `Call`'s
      `doIndirect` is `@ReportPolymorphism.Megamorphic`, and the cache
      initializer that reported in its place (`Trampoline.megamorphic`) is
      gone with its inverted test. The trampoline's tail-call caches still
      report themselves, since the first one reports and the others don't.
    - *Calls by bytecode index and root type* (GR-72833): `CallTarget`,
      `DirectCallNode`, `IndirectCallNode` and `RootNode` have overloads
      `call(int, Object[])`, `call(Node, int, Object[])` and
      `call(Class<? extends RootNode>, int, Object[])`, and *"recompiled
      varargs calls may select a new overload"*. None of ours does: every
      call passes its arguments as one `Object[]` (`Trampoline`,
      `SchemeRootNode.Call`, `FrameEvalNode`, `SClosure`'s interop call,
      `PromptRootNode`, `ProgramCompiler`), or a frame and a value with no
      `int` before them (`PromptDriver`'s resumes, `Ending`). Calling by the
      root's class was measured and not kept (M13-10, "Calls that name the
      callee's root class").
    - *`SandboxPolicy.UNTRUSTED` checks static objects* (GR-81694): records
      under `UNTRUSTED` (docs/graalvm-configuration.md, Sandboxing).
      `SandboxTest.Isolated` now runs a record under both policies.
    - *The Bytecode DSL* compares `float`/`double` constants by their bits
      (GR-80881) and serializes a `finally` handler's constants once
      (GR-80844): the prelude image is rebuilt with the build, and nothing
      else of ours depends on either. `storeBytecodeIndexInFrame`, ours,
      is still supported, as `BytecodeIndexMode.FRAME`. javac, with
      warnings as errors, found no deprecation.
    - *The native launcher's VM options*: 25.6's SubstrateVM reads
      `-XX:+PrintFlagsFinal`, `-XX:+IgnoreUnrecognizedVMOptions` and
      `-XX:+UnlockDiagnosticVMOptions` at run time (GR-80734, GR-80731), so
      `--vm.XX:+PrintFlagsFinal` lists the image's options (each labelled
      `{native image}`) where 25.5 stopped with *"Could not find option"*,
      and `--vm.XX:+IgnoreUnrecognizedVMOptions` lets an unknown `-XX:`
      option through, as `java` does (D17, "VM options").
  - *docs/upstream.md*: of its fourteen entries, 25.6 fixed one, the
    `@ReportPolymorphism` above; every other inverted test still passes,
    and the reproducers without a test (libgraal's instrumented
    compilations, the engine closed as the JVM exits, `ThreadDeath` in the
    generated roots) still reproduce.
  - *Measured* (#316 has the table): bench-check's 25 cases on the JVM and
    its 20 programs through the native launcher, first iteration and
    steady state (bench-check's metric), with copies of `main` (25.5,
    `7439d05`), an A/A copy of it and the branch (25.6) out of `bazel-out`,
    interleaved in a rotating order, a fresh process per run; every run
    started at a 1-minute load of 10 or less and stayed there (the
    machine's other project kept it at 40-120 for hours, so the JVM had
    two rounds and the native launcher one or two). Over the cases, the
    median ratio 25.6/25.5 was 0.995 steady and 1.00 first on the JVM,
    and 1.00 both natively, against A/A medians of 1.00 and 1.01: 25.6
    moves nothing beyond the noise of single runs, `fibc` (0.90) and
    `ctak` (0.95) on the JVM being the largest consistent changes, and the
    splitting change costs no case. bench/thresholds.json stays as it is.
    Two costs outside bench-check's programs were found later (M14-14,
    bench/README.md "What got slower over M13"): natively, `scheme`'s first
    iteration is 1.14 times as long, from the splitting change (112 split
    call targets instead of 69, 12 split copies of its interpreter's call
    closure invalidated during the warm-up, 159 first-tier compilations
    instead of 134; its steady state and the JVM's first iteration
    unchanged), left to M17-02; and `mperm`'s every iteration 1.06, a
    program that natively spends its time collecting, left to M17-08.
- **Platforms and C and C++ toolchains (decided in M10-01).** C and C++ are
  built with Bazel's own rules and toolchains, and which machine runs an
  action is a property of the execution platform it lands on, not of tags on
  rules. (The maintainer's choice: *"let's do Bazel's defaults, and have
  platforms defined so if I use Bazel and select macOS/darwin the build
  happens on my local laptop. Eventually we'll get remote Macs."*)
  - *The platforms* are defined in the repository (`bazel/platforms`), both
    in `--extra_execution_platforms` under `--config=remote`, Linux first:
    `linux_x86_64`, BuildBuddy's executors, with the constraints and
    `exec_properties` of `toolchains_buildbuddy`'s Ubuntu 22.04 platform
    (which it replaces: actions run in the same image; a platform of another
    name, and the new options, change the configurations' output paths, so
    the first build after the change missed the cache); and
    `macos_arm64`, this Mac, whose `exec_properties` are
    `{"no-remote-exec": "1"}`. Bazel adds a platform's `exec_properties`
    with a true-ish value to its actions' execution requirements (katre, in
    bazelbuild/bazel#22363: *"an exec property with a 'true-ish' value (like
    '1' or 'TRUE' or 'yes') has the key added to the exec info and
    requirements"*), so the Mac's actions run here while
    `--remote_executor` is set, and still read and write the remote cache.
    An action runs on the first platform that has the toolchains it needs:
    Java, Python, genrules and the Linux tests on the executors, and a C or
    C++ action for a macOS target, which needs the Xcode toolchain, on the
    Mac. Checked (`--subcommands`): for a macOS target, `launcher.cc`'s
    `CppCompile` and `CppLink` and the `NativeImage` action ran on
    `//bazel/platforms:macos_arm64`, locally, while `Javac` ran remotely on
    `linux_x86_64`; with `--platforms=//bazel/platforms:linux_x86_64` all
    three ran remotely.
  - *The C++ toolchains.* A Linux target uses `toolchains_buildbuddy`'s GCC
    toolchain on the executors (`--extra_toolchains`, as before); under
    `--config=local` on a Linux host, rules_cc's autodetected one. A macOS
    target uses `apple_support`'s Xcode toolchain (a `bazel_dep` above
    `rules_cc`, so it is registered first), with the Xcode pinned by an
    `xcode_config` (`--xcode_version_config`), as BuildBuddy's
    linux-to-mac-rbe-demo does, so a build doesn't depend on what a machine
    detects and remote Macs can share its cache. On a Mac, rules_cc's
    autodetection is off (`BAZEL_DO_NOT_DETECT_CPP_TOOLCHAIN=1`, in the
    `macos` config that `--enable_platform_specific_config` applies there):
    in `nix develop` it found Nix's clang wrapper.
  - *Rules that run the target's C compiler themselves* (native-image, for
    the native launcher's library; chibi-scheme's `make`) declare the C++
    toolchain type, so they land on the platform that has the target's
    toolchain, as the C++ rules do; their `no-remote-exec` tags go.
  - *Tests for a macOS target* run on it: with `--platforms=//bazel/platforms:macos_arm64`,
    Bazel 9's default test toolchain gives the test action an execution
    platform with all the target platform's constraints, the Mac (bazelbuild/bazel#25823;
    Bazel 8 needed `--use_target_platform_for_tests`, which 9 deprecates:
    *"make sure that all test target platform are registered as execution
    platforms"*, as both are). Before either, a test ran on the first
    execution platform, the executors. (bazelbuild/bazel#22777
    reports test actions reaching remote executors in spite of a
    platform's `no-remote-exec`; with the target platform's, the
    prototype's test ran on the Mac, and under Bazel 9 `launcher_vm_native`
    for the Mac ran in the Darwin sandbox.)
  - *Remote Macs later* are a change to `macos_arm64` alone: its
    `exec_properties` become the executors' (`"OSFamily": "Darwin"`,
    `"Arch": "arm64"`, and a `"Pool"` if they are in one) instead of
    `"no-remote-exec"`, and the `xcode_config` names their Xcode. Bazel 10
    stops forwarding `no-`, `supports-` and `disable-` keys to remote
    executors (bazelbuild/bazel#32010); until then the key is part of the
    Mac's actions' cache keys, which is harmless while only one machine
    runs them.
  - *Rejected:* compiling with the host's `c++` in a custom action (#211's
    first version): it uses no Bazel toolchain, so it can't move to remote
    Macs without its own logic, and its compiler is whatever is on the
    action's PATH. `no-remote-exec` tags chosen per rule by the target's OS
    (what the native image and chibi-scheme did): every rule
    has to know, and remote Macs need each changed. `--strategy=CppCompile=local`
    and other per-mnemonic strategies: they apply to Linux targets too, whose
    compiles must run on the executors. `cc_binary` with only the
    autodetected toolchain: for a macOS target under `--config=remote` its
    compile went to a Linux executor, with Nix's clang wrapper (`clang: not
    found`).
- *Rejected:* mx, GraalVM's build tool, which this project used until the
  measurements above: it reran every check and test on every run and
  needed CI sharding to stay fast. The Nix GraalVM as Bazel's JDK: a local
  path can't run on remote executors, and the pinned download is the same
  file. Importing the `truffle` suite from a pinned graal master commit with
  a matching labsjdk: a ~1.5 GB graal checkout plus a labsjdk whose JVMCI
  version must track the graal commit; revisit only if we need an unreleased
  Truffle fix. Maven or Gradle (no test caching across machines); Buck2
  (thinner open-source JVM support). Splitting `src/runtime` into libraries
  (values and printer below the rest): values need the context and the
  language for interop by design (D10), so the split needs hooks, and it
  reruns no fewer tests (every test loads the whole language) for a small
  compile-time gain.

### D12. Continuation strategy

- Re-entrant continuations come from Bytecode DSL yields at call sites, the
  segmented stack described above.
- *Rejected:* Loom's `jdk.internal.vm.Continuation` as the base (one-shot,
  can't be cloned, internal API); full CPS conversion (gives up Truffle's frame
  virtualization on every call); escape-only `call/cc` alone (not
  conformant).
- **Status: go** (M0-04). The M0 spike confirmed both open questions. See
  "Spike results" under "Continuations".
- Segments that only a prompt driver can reach (a stack-depth spill's) are
  resumed in place, once; any segment a continuation may reach is copied on
  every resume ("Owned segments" under "Continuations"). Copying every
  resume, as before, cost a spill-heavy recursion a third of its time.

### D13. Source positions, errors and tools come from Truffle

- **Source sections.** Every syntax object has a `SourceSection` (M3-01).
  The expander keeps it on the core AST, and the code generator wraps the
  operations it emits for a form in Bytecode DSL source sections
  (`beginSourceSection`). Truffle then maps every bytecode index to a file,
  line and column, so guest stack traces read `even?(lib.scm:12:3)` instead
  of `even?(Unknown)`. `storeBytecodeIndexInFrame` keeps the location exact
  across yields (continuation capture) and in compiled code.
- **Macros (M14-05).** Code a macro's use expands to is located at the
  use, and the code its user wrote inside the use (an operand the template
  passes on) where it was written. A template builds its lists afresh
  (`SyntaxRules.instantiate`), so they have no location of their own and
  report the section that encloses them, the use's; its identifiers and
  constants keep the template's. Those are located in the template only if
  it is in the file of the code around them (a user's macro in the
  program's file); a library's template is in the library's file, so they
  report the use too (`CodeGenerator.usable(Expr)`, `Expr.introduced`).
  What an error, the guest stack trace, a line breakpoint and a step over
  get, interpreted and compiled (`SourceLocationTest`, a case per row; its
  errors and frames under both tortures too, where the debugger isn't
  checked, "Yields and tools"):

  | Code | Error and its frame | Breakpoint and step |
  |---|---|---|
  | A user's macro, `(my-first y)` to `(list (car y))` | At the use, in the procedure that has it | The use is one statement: a line in the macro's definition stops at the next statement after it, not in the template |
  | An operand passed through a template, `(wrap (car y))` | Where the operand was written | The use's statement: an operand is a statement only where the template puts it in a body |
  | Nested macros: a template that uses another macro, a use in an operand | At the outer use; at the inner use for the operand's | The outer use's statement |
  | A recursive macro, `(my-or #f #f (list (car y)))` | Each expansion at the use, the last operand where written | Each expansion's `let` body is a statement at the use |
  | A macro that defines a macro | The defined macro's code at its own use | As a user's macro |
  | A macro that defines a procedure, `(def-getter get)` | The procedure's root and code at the defining use; its frames named by the user's name, `get` | A breakpoint on the defining use's line stops in the procedure too |
  | `do` | The loop's procedure at the `do`, named by its location (`<lambda@do.scm:2:3>`); the test, steps, commands and result where written | Each command is a statement; the loop's test and next iteration are statements at the `do` |
  | `case` | Each clause's code where written | A clause is an `if`'s branch, no statement: a breakpoint on its line stops at the `case` |
  | `guard` | The body and the clauses are procedures located at the guard; an error in a clause where written | The body's expressions are statements; a breakpoint on a caught `raise` is hit again as its frame ends, then a step stops in the clauses, at the guard ("Ending a guard's frames for tools"), as it does over a `raise` that is the body's last expression ("A tail call to an internal prompt") |
  | `parameterize` | The body is a procedure located at the `parameterize`; its code where written | The body's expressions are statements |
  | `define-record-type` | Its procedures are primitives: an error is at their call | The definition is statements at the form |
  | `delay` | The promise's procedure at the `delay`, its expression where written | The expression is no statement (an operand in the template): a breakpoint on its line stops at the enclosing statement; a step over `force` stops in the promise's procedure, at the `delay` |
  | A library's macro (the prelude's, a user's `.sld`), at the top level or in a procedure | At the use; a procedure of the library that the template calls in its own file | Nothing of the program is in the library's file |

  - *Fixed by M14-05:* code its user wrote that an expansion is as a whole
    (`do`'s step, which `(do "step" x y)` expands to, `and`'s and `or`'s last
    operand, a recursive macro's last) was located at the use unless it was
    a bare reference (M13-14): a call there, and its error, now has its own
    location (`Expander.expanded`). A library's template's identifiers and
    constants in a program's outermost root (a top-level `do` or
    `define-record-type`) were located in the library's file, which the
    builder opened for them, where every nested root leaves them out
    ("Nested root source sections", docs/upstream.md); now no root has them.
    A procedure bound by a variable a template introduced (`do`'s `loop`) was
    named by it in traces, the debugger and the profilers, a name the user
    never wrote, which a frame's scope doesn't show ("Scopes, names"); it is
    named by its location now.
  - *Without tools nothing else changes:* the instructions are the same,
    only the source table and the roots' names (`CallSiteTest`'s budgets;
    the prelude image is 96 bytes larger, 325,840 against 325,744, from
    those).
  - *Rejected:* locating a user's template's lists in the template (with a
    section per template pair): an error or a breakpoint in a template would
    be at every use at once, where the use is what tells them apart, and a
    library's could not be (the nested-root bug). Making a `case` clause or
    `delay`'s expression a statement: statements are D13's ("Where the tags
    sit"), and an `if`'s branch is none wherever it comes from.
- **Errors are Truffle exceptions.** `SchemeError` stays an
  `AbstractTruffleException` (D8). Through interop it reports its exception
  type: syntax errors from the reader and expander are `PARSE_ERROR`, and
  input that merely stops early is incomplete source, so a REPL can ask for
  more; `exit` is `EXIT`; everything else is `RUNTIME_ERROR`. Each has its
  source location, which names the file, line and column, and which the
  launcher prints before the message (D8, "Messages"). Message wording
  stays outside conformance (D8).
- **Tools.** The generated bytecode carries Truffle's standard
  instrumentation tags with `enableTagInstrumentation`, so the debugger
  (DAP, the Chrome inspector), the profilers and other instruments work on
  Scheme code. Instrumentation is off until a tool attaches, so it costs
  nothing otherwise (the Bytecode DSL user guide, "Instrumentation": tag
  instructions are added by reparsing when a tool asks for them).
  `bazel-bin/scheme` ships the debugger's servers, the profilers and the
  coverage tool (D17, `//bazel:tools_modules`), and `//tests:tools` checks
  each against Scheme code (the coverage tool's statement, line and root
  coverage exactly, in its JSON and LCOV outputs); the native launcher
  ships none (#219). docs/usage.md's tools section rates each tool.
  - *Where the tags sit.* Root: every root, by the Bytecode DSL. Root body:
    the body after the prologue binds the arguments, by the compiler
    (`enableRootBodyTagging = false`): `RootBodyTag` says *"when the
    implementation copies `Frame#getArguments()` into frame slots, it should
    do it before this node"*, and the DSL's automatic one enclosed the
    binding, so a tool entering a body saw no arguments. Statement: each
    expression of a body sequence, a lambda's, `let`'s or `letrec*`'s body
    of one expression (so a step goes from a let's bindings to its body),
    each top-level form, a top-level definition at its form. Call: every
    call. Expression: every expression in value position. Read and write of
    a variable: a reference, and a `set!` or a top-level definition, of a
    variable the user's code names ("Variables' reads and writes", below).
  - *Every tagged node has a location.* `StandardTags` asks that a tagged
    node have a source section if its root has one, and Truffle's debugger
    warns of one without (*"Nodes tagged with standard tags should have a
    source section attached"*, `SuspendedContext`). A root's own section is
    the one that encloses its `Root` operation (the user guide, "Source
    information": *"enclose the Root operation in appropriate Source and
    SourceSection operations"*): a lambda's is its expression's, which the
    enclosing root opened; the outermost root (a program, a library body,
    `load`'s file) opens its own around it. Without that, a program's root
    had no section, and the coverage tool, which groups a root's statements
    by it, failed writing JSON and LCOV. Code that `eval` compiles from a
    datum has no source of its own (R7RS §6.12), so it is located at the
    call of `eval` (the innermost Scheme frame's location when it compiles):
    the debugger steps into it there, and profilers and coverage show it
    there. Called from the host, nothing locates it, and it has no
    statement or call tags (its root keeps the DSL's root tag, which
    `sandbox.MaxStackFrames` counts). *Rejected:* leaving all of `eval`'s
    code untagged: `sandbox.MaxStatements`, which counts statements, would
    then not count a loop that `eval` runs.
  - *A unit's roots load together.* Instruments see a root when its call
    target is made, and the debugger resolves a line breakpoint to the
    nearest statement among the roots loaded so far. A lambda's call target
    used to be made with its first closure, so a breakpoint on a line in a
    procedure resolved first to the top-level definition that encloses it,
    and stopped there once before moving. `ProgramCompiler` makes every
    root's call target when it compiles a unit, outermost first, as SL's
    parser does.
  - *Yields and tools.* A frame that suspends (a spill past the spill depth,
    a capture, every non-tail call under torture) is a Bytecode DSL yield,
    which every enclosing tag reports as `onYield`, and its resumption as
    `onResume`. Tools that don't override those take them for a return and
    an entry (M12-07, docs/upstream.md, each with a reproducer and its issue
    text): the CPU tracer and the coverage tool count a resumed frame as
    another entry of its procedure and of the statement it was in (a
    301-deep recursion spilled past 50 counts 555 of each), and a line
    breakpoint is hit again when a frame resumes in its statement. The
    debugger's stepping takes a yield for a generator's suspension: a step
    that started in a frame waits for that frame's resumption, and a step
    over a call during which the frame spilled stops at the next statement,
    as it should (`SteppingTest`). But to the debugger, a resumed frame's
    caller is what resumed it: a step out of (or over the end of) a frame
    resumed from the heap stops in the root prompt, not in the frame the
    prompt resumes next, which is a new call to it, so only a step into goes
    on there (docs/upstream.md, "A resumed frame returns to what resumed
    it", a feature request). A step through an escape (invoking `k`,
    which abandons the frames between: an APPLY or ESCAPE capture) would
    never complete, as the abandoned frame never resumes, so with tools
    such a frame doesn't suspend (below). Nor would a step over a `raise`
    that a `guard` catches, whose frames suspend and are dropped, so with
    tools those end as the guard catches (below).
    The CPU sampler walks stacks and isn't affected.
  - *Ending an escaped frame for tools (M12-06).* A frame that a
    continuation's invocation abandons (an APPLY or ESCAPE capture) has
    nothing to suspend for: `Capture.addSegment` drops it. So in bytecode
    with tags (a tool asked for them), a call site that gets such a capture
    throws it instead, as `AbandonedFrames` (from `IsValue`, and from the
    root for an `Intrinsics` operation whose `raise` came back with one,
    `AbandonedFrame`). It is a `ControlFlowException` and the Bytecode DSL's
    one *unwind exception* (`GenerateBytecode.unwindExceptions`, Truffle
    25.5): the generated interpreter passes it to the tags around the throw,
    which report an exceptional return, and to nothing else (no interception
    hook, no guest handler, no `EpilogExceptional`; our bytecode has no
    `finally` handlers). It leaves every frame the capture abandons, and the
    prompt that the frames return to catches it and goes on with the
    capture, as if the frame below had returned it (the prompt driver's
    calls and resumes, and the root prompt's call of the program). To the
    debugger the frames have ended, as for an exception, so a step over
    `(k v)` stops at the next statement that runs: for an escape-only `k`, the
    statement after the `call/cc` in the frame that called it; for a full
    continuation, the statement the resumed frame is in (a `let`'s, whose
    binding takes the value), then the next one. A step out of the frame
    that called `k` stops at the same place. A control-flow exception is no
    guest exception, so exception breakpoints don't stop at it (Truffle's
    `Breakpoint` leaves them out), and no Scheme code sees it.
    - *Only with tools.* Without tags nothing changes: the check is on the
      capture path of `IsValue` only, and the code the JIT and the native
      image compile has no tags (the native launcher has no tools). Nor
      under `UNTRUSTED`, whose bytecode has every tag from the start for the
      sandbox's limits (D10) and whose isolate has no debugger: there the
      frames suspend as before, which the sandbox counts as returns. The CPU
      tracer's and the coverage tool's counts, and
      `sandbox.MaxStackFrames`'s, are as before: they count entries, and a
      yield was a return to them too.
    - *What it costs with tools.* An escape that leaves frames is a Java
      exception through the host-compiled interpreter, which deoptimizes as
      M9-04 found ("Escape-only `k` returns too"). With the coverage tool on
      (JIT, a process each, interleaved), `puzzle`'s first iteration took
      0.24-0.27 s in 6 runs of 8 and 0.69-0.74 s in 2 (`main` 0.26-0.28 s in
      all 8), and its later ones 0.041 s against 0.044 s; `ctak` and `fibc`
      were the same (3 runs each).
    - *Why an unwind exception.* Any other control-flow exception reaches no
      tag: the generated `continueAt` rethrows it before it looks for a
      handler (`resolveThrowable`), so no tool sees the frame end and the
      debugger's depth drifts by one per frame (#285's second attempt, with
      `AbandonedFrame`). A Truffle exception (`AbstractTruffleException`)
      reaches the tags too, and a prototype with one stepped the same way,
      but an exception breakpoint ("pause on exceptions", caught or
      uncaught) stopped at every escape: Truffle's debugger leaves out only
      control-flow exceptions and `ThreadDeath`, and counts an exception
      that is no guest exception as uncaught.
    - *Rejected: a return from the call site, with the prompt roots
      internal* (#285's first attempt and its "what a fix needs").
      `CallSiteEmitter` emitted `CallSite(Call(...),
      Block(IfThen(Abandons(), Return(Abandon())),
      Resumed(SuspendFrame())))`, 10 instructions after the call against
      M7-02's 6 (`CallSiteTest`), and `PromptRootNode`, `EscapeRootNode` and
      `PromptProcedureRootNode` were internal, so that the debugger looks
      past them for the caller. It cost nothing measurable either (below),
      but a normal return makes the debugger stop after the call in the
      caller, with the returned capture as the value: a step over `(k 5)`
      stopped first after `call/cc` with `#<capture>`, and when `k` was
      invoked from a procedure the receiver called, once more in each
      abandoned frame (`<lambda>:11=#<capture>`, after the call of that
      procedure, which never finishes). The internal prompts took
      `<prompt>`, `call/cc` and `%call-with-prompt` out of guest stack
      traces (the error messages were the same), and a step out of a frame
      resumed from the heap then ran to the end instead of stopping in
      `<prompt>` (M12-07's `SteppingTest`). So M7-02's budget stays 6 and
      the prompts stay external. (M14-04 then made `call/cc`'s and
      `%call-with-prompt`'s internal, for traces, D8's (c): "A tail call to
      an internal prompt", below.)
    - *Measured.* Copies of each build, an Apple M3 Max shared with other
      agents. Each program in a process of its own, 15 iterations at
      `bench-check`'s workloads, the first iteration and the median of the
      last five, in rounds that run `main` twice (an A/A pair); runs whose
      1-minute load was above 10 left out. The unwind exception, against
      #295's `main`: `fib`, `tak`, `ctak`, `fibc` and `puzzle`, JIT and
      native launcher, 6 rounds (load 5.4-15.6, 51 of 180 runs left out),
      and `ctak` and `fibc` in 6 more (load 4.8-6.5): every median within
      1.5% of `main`'s and within its A/A pair's spread (`ctak`'s steady
      state 98.9 ms on `main` and 98.4 with it, natively 99.3 and 98.9;
      `fibc`'s 61.6 and 61.4, natively 57.0 and 57.1; their first iterations
      274 and 270, 168 and 170, 216 and 217, 118 and 118), and
      `continueAt`'s host compilations the same sizes as `main`'s (below).
      The return and the Truffle exception, against #294's `main`: `fib`,
      `tak`, `ctak` and `fibc`, 8 rounds, load 3.9-7.4, JIT and native
      launcher, every median within 1.5% of `main`'s, as were the A/A pairs;
      the other 16 programs of `bench-check`, 4 rounds, load 3.5-12.7 (22 of
      512 runs left out), each within its A/A pair's spread, up to 10% at
      that load. `continueAt`'s host compilations
      (`-Djdk.graal.PrintCompilation=true`, interpreted `ctak` and
      `parsing`, two runs each) were the same sizes for all of them: 40-42
      KB of bytecode and 12-16 KB of code for the first, 47-85 KB and 21-38
      KB for the later ones.
  - *Ending a guard's frames for tools (M13-09).* A `guard` that catches a
    raise has suspended the frames between the `raise` and itself into a
    composable continuation (a DELIMITED capture, D4), which it drops. They
    can't throw instead, as an escape's do: if no clause matches, the guard
    reinstates them. Suspended, each is a generator's to the debugger, so a
    step over a call that raised waited for a resumption that never comes.
    So when such a capture aborts to its prompt, the prompt's driver ends
    each of its frames whose bytecode has tags (`PromptDriver.endForTools`;
    not under `UNTRUSTED`, as above): resumed from a copy with an `Ending`
    as its value, the frame's call site (`Resumed`) ends the frames it
    called, then throws `AbandonedFrames`, the unwind exception above, which
    its tags take for an exceptional return. A step over the `raise` then
    stops at the next statement that runs: the guard's clauses (located at
    the guard, in the procedure the guard makes of them).
    - *At the abort, not when a clause matches.* Only the clauses can tell,
      and they run after the abort, in the guard's dynamic environment (R7RS
      §4.2.7); a step that still waited would pass them. Every DELIMITED
      capture is a guard's (prompts aren't exposed, D4). If no clause
      matches, the continuation is reinstated, and its frames resume from
      copies, which tools take for calls, as any resumed frame (above).
    - *A copy is the same frame.* The debugger matches a frame's resumption
      with its yield by `RootNode.isSameFrame`, which Truffle provides for
      this (*"Frame comparison is used to match the particular yielded and
      resumed execution"*), by identity unless a language says otherwise. A
      shared segment is resumed from a copy (AGENTS.md rule 3), so
      `SchemeRootNode.isSameFrame` also takes a frame for the same as one
      with its arguments array, which a copy shares ("Copying a frame"). A
      step over a call during which the frame's continuation was captured
      and re-entered now stops at its next statement too.
    - *Nested, as the frames were on the stack.* Each frame ends inside the
      one that called it, as an exception unwinding them would: the frames
      outside the frame a step started in end before it, while the step
      still waits for it, and those inside it end deeper than it, where a
      step over doesn't stop. Ended one after the other, innermost first,
      each frame outside the stepping one stopped at the statement it was
      in, as it ended (a prototype). Only the 64 innermost frames nest, a
      Java call each (AGENTS.md rule 4); the ones outside them end first,
      one after the other, outermost first, so only a step that started
      more than 64 frames out from the `raise` can stop on its way.
    - *What it costs.* Nothing without tools: the driver looks for tags only
      once a tool has asked for them in some root of the engine, an
      `Assumption` of the language (`noTags`) that `SchemeRootNode`'s
      `prepareForInstrumentation` invalidates (the Bytecode DSL's own
      override calls it), and which compiled code reads as a constant. With
      tools, a walk of the capture's segments, testing each one's bytecode
      for a tag tree, and a copy and a call per frame that has tags. The
      frames' resumptions are entries to the tools that take a resumption
      for one ("Yields and tools"): the CPU tracer and the coverage tool
      count the frames of a caught raise twice, and a line breakpoint on a
      statement a caught raise was in is hit again as its frame ends.
    - *Measured.* Copies of each build, an Apple M3 Max shared with other
      agents. A loop of 100,000 caught raises (half of them a symbol raised
      in the guard's body, half a number raised five calls down), 15
      iterations a process, the first and the median of the last five, in
      8 interleaved rounds that run `main` twice (an A/A pair), each run
      started below a 1-minute load of 9 and none passing 10 (8.8-9.5).
      JIT: first iteration 308 ms against `main`'s 315 and 319, steady state
      23.2 against 23.3 and 23.3; native launcher: 112 against 114 and 114,
      and 27.9 against 28.1 and 28.3. Without the assumption, the walk at
      every caught raise made the steady state 6.5% slower JIT (24.7 against
      23.1 and 23.3) and 4% natively (29.3 against 28.3 and 28.0), 6 rounds.
    - *Rejected:* ending the frames one after the other (the stops above);
      ending them when a clause matches (`guard`'s clauses would call the
      runtime between a test and its body, a call on every caught raise
      with or without tools, and the abort above already decides); resuming
      the original frames to end them (rule 3: the continuation may yet be
      reinstated); a frame slot for a frame's identity (a slot in every
      frame, where the arguments array is one already).
  - *A tail call to an internal prompt (M14-04's follow-up).* `call/cc`'s
    prompt (`EscapeRootNode`) and `guard`'s (`%call-with-prompt`) are
    internal roots (M14-04, D8's (c)), and Truffle's debugger looks past an
    internal frame for the caller of a frame that returns
    (`DebuggerSession.findCurrentCaller`). A frame that such a prompt's
    driver called, and that ended in a tail call, returned the call to the
    driver, which makes it. To the debugger the frame had returned, so a
    step in it stopped after the call in the nearest frame that isn't
    internal, the program's call of the `guard` or `call/cc`, with the tail
    call as that call's value (`tail:3=#<tail call (raise oops)>`), though
    that call goes on. A step over a `raise` that is a guard body's last
    expression stopped there, and the guard's clauses ran unseen (#343's
    follow-up). Before M14-04 it stopped in `%call-with-prompt`, at no
    location.
    - *The frame ends.* With tools, such a frame ends by throwing its tail
      call (`AbandonedFrames`, the unwind exception above, carrying the
      `TailCall`) instead of returning it, and the driver catches it and
      makes the call. To the tools the frame has ended, as an escaped one
      has, and the procedure it tail-calls runs in its place, at its depth:
      a step over the tail call stops at that procedure's first statement,
      and over a call of `raise` that the guard catches, in the clauses. A
      frame whose caller is shown keeps the convention below (D13's
      `#<tail call (g 2)>`): it returns its tail call, and a step stops
      after the call in the caller, which makes it. Not under `UNTRUSTED`,
      as above.
    - *Which frame.* The driver of an internal prompt marks the call it
      makes with its procedure and the stack use the frame runs at
      (`SchemeContext.promptCallUse`; each non-tail call adds to the stack
      use, "Stack-depth spill", so no frame nested in it has the same), and
      unmarks it when the call ends; a frame of that procedure at that stack
      use throws. Not the arguments array's identity: compiled code may run
      on a copy of it (`SchemeRootNode.releaseArguments`).
    - *`guard`'s body is its prompt's thunk.* The prompt called a prelude
      thunk that installed the handler (`with-exception-handler`) and
      called the body (`call-with-values`), so the body's tail call went to
      an internal frame that isn't a prompt, which only returns it.
      `%guard` now installs the handler around the prompt, which calls the
      body; the body's values come back as one object, and the guard sets
      its own dynamic environment back when the prompt returns or aborts.
      A guard has two frames fewer, and no `apply` of the body's values.
      An error that leaves a frame `%call-with-prompt`'s driver called (a
      primitive run in place as the body's last expression, D8's (g)) is
      raised inside the prompt, by the driver, as the call site that called
      the frame would raise it, so the guard's handler gets it with the
      prompt still there; so is one that leaves the frame before a
      flattened `%call-with-prompt` in a resumed continuation.
    - *`%call-with-prompt` calls indirectly.* Its root is every guard's, so
      its driver's inline cache kept the first bodies it saw, and inlined
      them and what they tail-call into `%guard`'s compiled code. Compiled
      immediately, Larceny's `write` section, whose tests all run in one
      guard, then failed: its `call-with-values`' `(producer)` site (M13-04,
      above) recompiled `%guard`'s `run` until Truffle's deoptimization
      cycle detection bailed out. With no cache, a body is a call target of
      its own, as it was behind `call-with-values`.
    - *What it costs.* Nothing without tools: the check is on
      `MakeTailCall`'s path with tools, after `noTags`, and the driver marks
      its calls only behind `noTags`. With tools, two loads and compares
      per tail call. `guard` without tools is faster, with two frames,
      `with-exception-handler`, `call-with-values` and an `apply` fewer.
      Copies of each build, an Apple M3 Max shared with other agents, JIT:
      a loop of 100,000 caught raises (half a symbol raised as the body's
      last expression, half a number raised five calls down) and one of a
      million guards whose body returns, 15 iterations a process, the
      first and the median of the last five, in 6 interleaved rounds that
      run `main` twice (an A/A pair), load 4.4-6.6. Caught raises: first
      iteration 265 ms against `main`'s 303 and 276, steady state 15.9
      against 28.1 and 28.4; guards entered: 288 against 544 and 540, and
      22.0 against 144.5 and 143.1.
    - *Rejected:* the prompt roots external again (the step stopped in
      `%call-with-prompt`, at no location, and the roots showed in traces);
      a guard body's last expression as a non-tail call (a frame more in
      every caught raise's capture, with or without tools); every tail call
      thrown, with tools (no stop after a tail call in a shown caller, and
      an exception per tail call, under the coverage tool too); the caller
      found by a stack walk at each tail call, with tools (as costly). A
      frame that an internal frame which isn't a prompt called (`map`'s
      procedure) still returns its tail call to it, and a step stops after
      the call in the program, as Truffle does past every internal frame
      (`SteppingTest.preludeFramesAreSkipped`).
  - *Variables' reads and writes (M13-14).* Every reference to a variable
    the user's code names is tagged `ReadVariableTag`, and every `set!` of
    one, every top-level definition and every binding (M14-06, below)
    `WriteVariableTag`, each with a node
    object whose one member, `readVariableName` or `writeVariableName`, is
    the variable's name, as `StandardTags` asks of both. Until Truffle 25.6
    a Bytecode DSL root couldn't give a tagged node a node object, so the
    tags would have had no names; 25.6's
    `BytecodeRootNode.getInstrumentationNodeObject(TagTreeNode)` is the hook
    (its javadoc names these two tags), and `SchemeRootNode` implements it.
    - *Who uses them.* Not the debugger: at 25.6.5.1, Truffle's debugger
      API, the DAP server and the Chrome inspector neither filter on either
      tag nor read a node object, but a `TryBlockTag`'s (neither tag is in
      the debugger API's sources or the two tools' jars;
      `BreakpointExceptionFilter` reads a try block's `catches`). Their users
      are the Language Server (`StandardTags`: documentHighlight, hover,
      definition and references), Insight and an embedder's own
      instruments, none of which `bazel-bin/scheme` ships (D17). What the
      tags give them is the variable at each read and write, its name and
      the value read; and, before anything else, a language that doesn't
      fail: an instrument whose filter names a tag the language doesn't
      provide makes the Bytecode DSL's generated `prepareForInstrumentation`
      throw, in every root it visits (*"Invalid tag specified. Tag
      '...StandardTags$WriteVariableTag' not provided by language"*, so
      `Context.eval` failed as soon as one was attached), which is why
      `DebuggerTags.AlwaysHalt` is provided though no node carries it.
    - *Which variables.* A local that a frame's scope shows (M6-05: not a
      macro's own variable, a compiler temporary or a `%` internal), a
      captured variable, the running closure as its fixed letrec* variable
      (D2), and a global that isn't one of the runtime's `%` internals.
      Only where the reference or the form has a location of its own in its
      root's source: a reference in the template of a library's macro has
      none ("Macros", above), so `list` in a library macro's
      expansion is no read at the macro's use. A macro's use that expands to
      a bare reference (`(or x)` to `x`) is located at the identifier, where
      it was written, as other code its user wrote is ("Macros"): else
      `or`'s last operand, whose use `(or x)` is in the prelude's template,
      had no location in the program.
      A read's node is the identifier; a write's is its `set!` or `define`
      form, or a binding's identifier (below), whose name is a string,
      which `WriteVariableTag` takes to mean the variable is at the node's
      section. A read in value position is one node with its
      `ExpressionTag`.
    - *Bindings (M14-06).* The core AST keeps where a binding's identifier
      is (`Var.source`, which the expander sets as it binds the
      identifier), and each binding of a variable a frame's scope shows is
      a write at its identifier: a `let`'s, `let*`'s, `letrec`'s and
      `letrec*`'s, an internal definition's, a named `let`'s and a `do`'s
      variables as the loop starts, and a procedure's parameters, a rest
      parameter included, each time a call binds them. Until M14-06 none
      was, as the core AST kept no section for a binding's identifier: the
      Language Server's "definition" of a local found nothing. The write
      encloses its init's instructions and the store, as a `set!`'s does; a
      parameter's encloses the one instruction that binds every argument
      (`BindArguments`), or its own store where there is none (a rest
      parameter, or more than 31).
      - *Nothing else moves.* The identifier's section opens around the
        write's tag, so the code the write encloses goes back into the
        section that was open around the binding wherever it would
        otherwise report the identifier: an init with no section of its own
        (a library macro's template's, "Macros"), and `BindArguments`,
        whose arity error and samples are the procedure's. Only the store,
        which can't fail, reports the identifier. Errors, stack traces, line
        breakpoints and steps are where they were.
      - *Parameters bound by one instruction.* Their writes nest around it,
        in order, each enclosing the next, and the hook finds which one a
        write is by how many writes it encloses: the outermost is the first
        parameter a scope shows. Either each of those has its write or none
        does (one whose identifier has no location in the root's source), so
        that the count never names the wrong one. A tool sees them return
        innermost first, the last parameter's first.
      - *Not writes.* A loop's next iteration: a self tail call ("Calls and
        tail calls") or a contified loop's call (plan.md M7-02) stores the
        new arguments and jumps back, and a possible self tail call stores
        them before it knows whether it loops, so they would be writes of a
        frame the call may leave. A contified loop's own variable (a named
        `let`'s `loop`), which has no storage and is never a value.
        `letrec*`'s placeholders, the unspecified values its variables hold
        before their inits run. A variable a macro's template introduces
        (`do`'s loop), as for reads.
      - *Rejected:* the binding's form as the write's node, with a node
        object that names the variable at its identifier (`StandardTags`
        allows a name with a source location), and one write at the
        procedure for every parameter, with their names in an array (which
        it also allows): both need each identifier's section where the hook
        can find it, a side table (below). Binding each parameter with an
        instruction of its own in bytecode with tools: the code generator
        doesn't know which tags a root is built with (the Bytecode DSL
        reparses it with the same builder calls), and the bytecode without
        tools must stay as it is.
    - *Names found when asked.* Nothing stores them: the hook reads the
      instructions the tag encloses, when a tool asks for the node object
      (Truffle keeps it per event context). A read encloses only the
      variable's load (a local, the running closure then `LoadCaptured` for
      a captured variable, the running closure itself, or a global's
      `GlobalRef`, with a box's `BoxRef`); a write's own operation is its
      last `GlobalSet`, `GlobalDefine` or `BoxSet`, after its value's
      instructions, which can assign other variables: a global's cell has
      the name, and a box's load is the write's first instruction. A local's
      name is the bytecode's local name, a captured variable's and the
      running closure's the root's names that scopes use (M6-05). A
      binding's write ends with its local's store (`StoreLocal`), or a box's
      `BoxSet` for an assigned `letrec*` variable; a parameter's encloses
      `BindArguments`, whose locals are the parameters, of which it is the
      one its nesting names (above). Which other tags are among the
      instructions depends on what tools asked for, so the hook doesn't rely
      on them.
    - *What it costs.* Nothing without a tool that asks for them: the
      compiler makes the builder calls, but the Bytecode DSL's builder
      emits nothing for a tag the root's configuration doesn't hold
      (`beginTag` returns at once), so the bytecode, and the interpreter's,
      the JIT's and the native image's code, are what they were. A tool that
      asks for other tags (the debugger, coverage, the profilers) doesn't get
      these. The compiler tests each located expression once more. Under
      `UNTRUSTED`, where the guest's roots are built with their tags (D10,
      "`sandbox.MaxASTDepth` under `UNTRUSTED`"), they are built with every
      tag but these two, so that the sandbox's interpreter runs no more tag
      instructions and `MaxASTDepth` measures the depth it did; a tool there
      that asks for them still gets them. A binding's write also opens
      source sections, which a root keeps whatever tags it has: its
      identifier's, and the one it goes back into where it does. M14-06
      measured them: the 417 roots of a probe (a program with every binding
      form, and the prelude units of `map`, `assoc` and `for-each`) have the
      same 13,183 instructions, and 9,526 source table entries where they
      had 8,181 (+16%); the prelude image is 345,976 bytes where it was
      333,148 (+12,828, +3.9%).
    - *Rejected:* a side table of names per root, built with its code (in
      every root and the prelude image, for a tool that may never attach);
      the identifier's text in the source section (a macro's use, `|a b|`,
      `#!fold-case`); the tags without node objects (`StandardTags` requires
      the name, and the Language Server can't do without it); not providing
      them (an instrument that asks for them fails the language, above).
- **Logging.** The language logs through Truffle (`TruffleLogger`), so
  `--log.scheme.level=FINE` (the launcher), `-Dpolyglot.log.scheme.level=FINE`
  or `Context.Builder.option("log.scheme.level", "FINE")` turns it on, and
  `--log.file` or the builder's `logHandler` says where it goes
  (docs/usage.md, "Logging"). One logger per component, each a static final
  `TruffleLogger` (`SchemeLogs`), so `--log.scheme.<component>.level` turns
  on one:
  - `scheme.spill`: each spill (how many frames moved to the heap, and the
    limit), and the stack measurement or `scheme.StackSize` that set the
    limit ("Stack-depth spill");
  - `scheme.continuations`: a full continuation captured and re-entered, a
    composable one captured up to its prompt (which every `guard` that
    catches does, D4) and reinstated, each with its number of frames;
  - `scheme.prelude`: whether the standard libraries were restored from the
    prelude image (and why the build-time image wasn't used, if it wasn't)
    or expanded, and how long it took; it was `scheme.preludeImage` (M7-05);
  - `scheme.library`: each library loaded, from which file, and how long it
    took; a library not found, with the directories it was looked for in.
  - *Only rare events, all at `FINE`.* Not a call, a resume of a pending
    frame or a primitive's error: a recursion a million deep spills about 40
    times, and a line per frame would be a million. *Cost when off: none.*
    Each site tests `isLoggable(Level.FINE)` on the static final logger, which
    partial evaluation folds to a constant (its level is compilation final,
    under an assumption that a level change invalidates), and logs in a
    `@TruffleBoundary` method; the prompt driver's sites are on its capture
    and spill paths, never on a return. Measured, the build before and after
    (interleaved, fresh JVMs, the median of each JVM's rounds 4 to 11, load
    4.1 to 7.5): the `guard`/`raise` micro-benchmark of D8 within 2% each way
    (a raised symbol 26.1 and 26.4 ms, `(car i)` caught 67.8 and 67.1, an
    error 10 frames down 94.0 and 95.8), a recursion a million deep 73.3
    and 73.5 ms, and 20,000 `call/cc`s captured 10 frames down and re-entered
    twice 67.1 and 66.6 ms; `bench-check` passes (machine factor 1.03, every benchmark
    within 0.80 to 1.07 of its baseline adjusted, load 8.5 to 10.0).
  - *Rejected:* a logger per context or per root node (Truffle binds a static
    logger to the current context's options itself); `FINER` for every
    pending frame resumed (a line per frame even when asked only for spills).
- **Allocations (M7-07).** The language reports the Scheme objects it makes
  to the context's `AllocationReporter`, which the memory tracer
  (`--memtracer`) listens to: closures and rest-argument lists where the
  bytecode makes them, and the results of the primitives whose
  `PrimitiveSpec` says they allocate (`allocating()`, or `allocatingList()`
  for a list of new pairs), wrapped in a reporting node. Each report has an
  estimate of the object's size (`Allocations.sizeOf`). Until a listener is
  active in some context, a report is one check of a language-wide
  assumption that the first active listener invalidates, so compiled code
  pays nothing. The reporter is the engine's, so each context removes the
  listener it added when it is disposed (M8-02): else a shared engine kept
  every closed context's language instance and its code. Boxes aren't reported: an allocation listener takes only
  interop values. An object is reported once it exists, so `onEnter` and
  `onReturnValue` follow each other. Frames on the heap reach error traces, the debugger and the
  sampler too: see "Spilled frames in tools" above.
- **Scopes, names and evaluation in a frame (M6-05).** A frame's scope
  (`tagTreeNodeLibrary`, `FrameScope`) shows the variables Scheme code there
  can refer to: the locals live at that bytecode index (a let's and a
  letrec*'s locals are scoped to their block, so an inner binding hides an
  outer one), the running closure's captured variables (their names are
  root fields, `capturedNames`), and a fixed letrec* variable's own closure.
  A `Box` shows its contents. Compiler temporaries and the variables of a
  macro's template (bound by an identifier with an introduction scope, which
  no code the user wrote can refer to) are unnamed locals, so they don't
  show. Only boxed variables are writable, from the scope or by `set!` in
  evaluated code: every other variable is immutable as Scheme sees it, and
  its frame slot or captured value is a copy that closures and continuation
  segments (immutable, AGENTS.md rule 3) share. `DebugStackFrame.eval`
  compiles the code (`parse(InlineParsingRequest)`) as a body whose
  parameters are the frame's variables, and passes a boxed variable as its
  Box. Its global names resolve in the frame's own top level (M7-07): every
  root of an isolated program (D15), of a library (D7), or of code that
  `eval` or `load` compiles into an immutable environment (R7RS §6.12:
  `environment`, `scheme-report-environment`, `null-environment`) records
  that top-level scope and namespace (`SchemeRootNode.getTopLevel`), and
  code evaluated in its frames sees exactly its imports and definitions,
  exported or not; elsewhere, the interaction environment. The prelude
  image saves a standard library's top level with each of its roots (a
  value record of the library's scope and namespace, by index), so a
  restored root has it too. Evaluated code may not `set!` an isolated
  program's own variables: the program was compiled as a closed unit,
  assuming only its own code assigns them (`EscapeAnalysis`). Nor an
  environment's, which are immutable (and all imports). A library isn't
  closed (a macro it exports may assign its variables from another unit),
  so code evaluated in its frames may. A procedure's frames are named by its
  binding (`define`, `let`, `letrec*`, `set!`, through a let body), if the
  user wrote its variable (not a macro's template: `do`'s `loop`, M14-05),
  else by its location, `<lambda@file.scm:3:5>`; a record type's procedures are
  primitives named by their bindings (D1), which have no frame when run in
  place;
  `write` still shows only binding names. A `TailCall` (what a procedure
  ending in a tail call returns, so a debugger's return value after stepping
  out of it) shows as the call it stands for, `#<tail call (g 2)>` (a frame
  an internal prompt called throws it instead, "A tail call to an internal
  prompt").
- Why: Truffle already does this well; positions and tags are data we have
  (syntax objects) handed to machinery we don't have to write.
- *Rejected:* the Bytecode DSL's default scope (raw slots: temporaries as
  `local3`, boxes as objects, no captured variables, and every slot
  writable, including a heap segment's); a parent scope with the globals
  (the debugger already shows the top scope, thousands of names, by itself).
- **The standard libraries come from a prelude image (M5-03, M7-05).** A
  `PreludeImage` holds the library bodies serialized with the Bytecode DSL
  (`enableSerialization`), and the expander's state (scopes, namespaces and
  their cells, syntactic bindings, macros as their `syntax-rules` forms,
  library exports) as records that refer to each other by index. A context
  rebuilds that state with its own symbols, scopes and cells, and
  deserializes and runs the bodies: nothing is read or expanded, and a
  macro is compiled again only when it is first used. Every value in the
  image is bytes (numbers, characters, strings, symbols, pairs, vectors with
  their storage, syntax objects, source sections); a new kind of constant
  needs a record kind and a new format number (`PreludeImage.FORMAT`).
  - **Built at build time (M7-05).** The build runs a context of the
    language's classes (`prelude_image` in `bazel/java_module.bzl`), which
    writes the image as it initializes (the constant option
    `scheme.PreludeImageWrite`, D17 "Constant options"), into
    `scheme.jar` beside the prelude (`scheme/prelude/prelude.image`). Bazel
    builds it again whenever a class or prelude file it is made from changes. So the first context of a
    process restores too.
  - **Staleness.** The image records the text of every prelude file the
    standard libraries read (and the ones they looked for and didn't find),
    the primitives' names and the core forms, and ends with a CRC32 of the
    rest. The language reads the bundled image once per JVM and uses it only
    if each of those files is byte for byte the one it bundles, the core
    forms and a context's primitives are the same, and the checksum matches;
    otherwise it logs why (`--log.scheme.prelude.level=FINE`) and
    expands. The comparison costs one read of the prelude files, which the
    prelude's `Source`s are then made from. Changes to the compiler itself
    are the build's to catch: the image is rebuilt with every build of the
    classes it depends on.
  - **Per JVM, as a fallback (M5-03).** Without a usable build-time image,
    the second context of a JVM that instantiates the libraries the normal
    way builds an image in memory, and later contexts restore from it. The
    first builds nothing, so a program run once pays nothing for it.
  - The internal option `scheme.PreludeImage=false` turns both off for a
    context (it then expands, and takes no part in building an image), and
    for every context of a process as `-Dpolyglot.scheme.PreludeImage=false`,
    which every engine reads. The constant option `scheme.PreludeImageFile`
    names an image file to use instead of the bundled one (tests). (Before
    M11-07 a system property, `scheme.preludeImage=false`, turned them off
    for the process; the option as a system property does the same, but the
    bundled image is still read, once, as `PreludeImage` is initialized.)
  - Numbers (M7-05) on an Apple M3 Max shared with other jobs (load 10 to
    20), medians of 15 (JVM) and 30 (native) fresh processes, the two
    variants interleaved; "expanding" is the same build with the image off
    (`-Dscheme.preludeImage=false`, the system property M11-07 replaced,
    given to native-image for the native launcher), which is what the first
    context did before:

    | | Expanding | Restoring |
    |---|---:|---:|
    | JVM: `Context` create and initialize, cold | 309 ms | 254 ms |
    | JVM: a hello-world program (the launcher's `java` command) | 380 ms | 348 ms |
    | Native launcher: a hello-world program | 16.9 ms, 27 MB | 14.4 ms, 22 MB |

    On the cold JVM, restoring costs about 70 ms against expanding's 95
    (most of it the Bytecode DSL replaying the builder calls, which is
    interpreted Java there); the rest of a cold context is the engine and the
    primitives. The image is 350 KB.
- Why per context: symbols, cells and scopes belong to a context (D1, D7),
  and compiled code embeds cells as constants, so roots can't be shared
  between contexts, and with `Context.create` each context has its own
  engine anyway. Why at build time as well as per JVM: the first context is
  the one a program run once pays for (the launcher, a script, a test
  process), and only a prebuilt image helps it; the staleness check makes
  the build step safe to forget.
- *Rejected:* sharing roots between the contexts of an engine (needs
  `ContextPolicy.SHARED` and globals looked up per context instead of
  constant cells, and doesn't help a context per engine); a hash of the
  prelude files instead of their text (needs a digest provider at startup
  for no saving: the files are read either way); checking the compiler's
  class files at run time (reading them costs more than the image saves,
  and the build already rebuilds the image with them).
- *Rejected:* hand-rolled position tracking in our own frames or exceptions
  (duplicates Truffle and doesn't reach tools).

### D14. Bodies may mix definitions and expressions

- R7RS §5.3.2 puts a body's definitions before its expressions and calls
  anything else "an error", which leaves the behaviour to the implementation.
  We accept definitions after expressions, with letrec* semantics over the
  whole body: every definition's variable is bound throughout, and the forms
  run in order (an expression before a definition is an anonymous binding).
- Why: real code does it (chibi, Gauche and Chicken accept it), it costs the
  expander nothing (partial expansion just keeps going past expressions), and
  a program that R7RS accepts means the same.
- *Rejected:* rejecting it (pedantic, breaks portable-in-practice code).
- **Groups of definitions (SRFI 251, plan.md M15-57).** 251 scopes each
  group of adjacent definitions over its own right-hand sides and the rest
  of the body (*"T[⟨definition⟩+ ⟨body⟩] ⟹ ((lambda () ⟨definition⟩+
  T[⟨body⟩]))"*), and makes it *"an error for a body-level command or an
  initialization expression of a definition in a body-level definition
  group to contain a free mention of an identifier defined in a subsequent
  ("downstream") body-level definition group in the same body"*. A body
  that keeps that rule means the same with one recursive scope over the
  whole body, D14's: 251's rationale says such bodies *"have the same
  meaning under this proposal and SRFI-245"*, whose single scope is
  D14's. So D14 stays, and its bodies are 251's, with one addition:
  - *A group may define again what an earlier group defined.* D14 rejects
    a second definition of an identifier in a body (`duplicate definition
    of x`); 251 gives it a meaning when an expression comes between the
    two, the later group's scope nested in the earlier's: `(let () (define
    x 1) (display "hi ") (define x 2) (display x))` displays `hi 2`, as
    chibi-scheme does (with a warning). So a definition of an identifier
    that an earlier group of the same body defined starts 251's nested
    scope at its own group: that group and the rest of the body become a
    body of their own, with a fresh scope, the outer body's last
    expression (T's `((lambda () ...))`, without the procedure: a body as
    `(let () ...)`'s). It gives a meaning only to what was a syntax error,
    so every body D14 accepted means what it meant. Two definitions of an
    identifier in one group stay a duplicate (one `letrec*` scope, in R7RS
    and in 251). The top level is unchanged: 251 is about bodies.
  - *The visibility rule is not enforced.* 251 allows it (*"may be
    enforced during macro processing"*), but the bodies it rejects are the
    ones D14 accepts on purpose: a definition or expression that refers to
    a definition after a later expression, as procedures defined around a
    check that call each other do, keeps D14's whole-body scope. So 251's
    first example displays `the result is: 42`, as under chibi-scheme,
    where 251's nested scopes alone would give the outer `x`'s 0; both are
    what "an error" allows.
  - *`(srfi 251)` exports nothing.* The SRFI defines no binding, only
    bodies, which are its own with or without an import; the library is
    there so that `(import (srfi 251))`, and `cond-expand`'s `(library
    (srfi 251))` (D21: no `srfi-251` feature), say that a program relies on
    them. Not opt-in (D21) as a SRFI's bindings are: it binds nothing, and
    what it adds is a meaning for bodies that had none.
  - *No Java recursion (rule 4).* A nested body is a frame on the work
    loop's stack, and the rest of the outer body gets its scope as each
    form is taken, not copied per group, so a body of 20,000 groups that
    each define `x` again recurses in no Java and copies nothing per group:
    it expands and compiles in 7.7 s through `bazel-bin/scheme`, the same
    20,000 levels written as nested `(let () ...)` in 10.9 s (one run each,
    this machine, load 4-6), most of either in the code generator, whose
    time grows faster than the depth (a follow-up of M15-57's).
    (Corrected by M15-57's implementation: this first said "linear", which
    the expander alone nearly is, a binding's lookup scanning the name's
    others.)
  - *Rejected:* `(srfi 251)`'s own body forms (`lambda`, `define`, `let`
    and every form with a body, exported to replace (scheme base)'s, as
    D21 makes SRFIs opt-in): every binding form would need a copy, and a
    program an `except` for each, for bodies that mean what D14's mean but
    for the addition above. *Rejected:* 251's nested scope for every group
    after an expression: a body that refers forward across an expression,
    which D14 accepts (chibi-scheme, Gauche and Chicken do), would refer to
    an outer binding of the name instead, or to none, with no error.
    *Rejected:* enforcing the visibility rule: it rejects those same
    bodies.

### D15. Programs are isolated; the interaction environment is not

- A program (R7RS §5.1: text whose first form is `import`, run by the
  launcher or evaluated as a file) gets its own top level: it sees exactly
  the bindings its import sets give it, its own definitions, and nothing
  else. Assigning to an imported binding is an error (D7).
- Text without a leading `import` (REPL input, `Context.eval` snippets, the
  prelude's own environment) runs in the interaction environment (D7), which
  imports every standard library and persists across inputs.
- Core forms are bindings like any other: `(r7rs %primitives)` exports them,
  the standard libraries re-export them, and the expander's by-name
  fallback for core keywords goes away outside the interaction environment.
- Why: §5.1 and §5.2 define a program's environment by its imports;
  isolation is what makes `(import (only (scheme base) car))` mean something,
  and it is how libraries already work (M3-04).
- **What a context keeps of a finished program (plan.md M17-15)** is what
  something still uses. Its namespace and bindings are kept at its top-level
  scope (D3, "Where top-level bindings are kept"), which only its code and
  its syntax reach, so its globals' values go with its code: once no
  procedure, continuation or macro of it is left, and the embedder's
  `Source` is gone (Truffle's source cache keeps the parsed program for as
  long as that lives, and drops it at a later `eval`). A program's roots
  refer to each other, so a procedure that a program returned keeps all its
  globals, not only those the procedure names; a program that returns one
  and is done with some data sets the variable (D7). Libraries it
  imported stay instantiated (D7). So does, up to an inline cache's limit,
  the code of programs that passed procedures to a library's: the call in
  the library that ran them has them cached. That is bounded (4 programs a
  call, 12 for a tail call after the first), where the namespaces and
  bindings, kept in the context's tables until M17-15, grew with every
  program, and the time a lookup took with them.
  Measured: 5,000 small distinct programs in one context (each imports two
  libraries and defines a record type, three variables and a procedure), in
  a JVM with `-Xmx1g` and the serial collector, three interleaved runs with
  the JIT and two interpreted, this machine at a 1-minute load of 6.5 to
  8.2:

  | | 1st 1,000 programs | 2nd | 3rd | 4th | 5th | live heap after the 5th |
  |---|---:|---:|---:|---:|---:|---:|
  | JIT, before | 1.16-1.20 s | 2.17-2.24 | 4.72-4.84 | 9.08-9.13 | 9.98-10.09 | 189 MB |
  | JIT, after | 0.56-0.59 s | 0.25-0.26 | 0.21-0.22 | 0.18-0.19 | 0.17-0.19 | 43-44 MB |
  | interpreter, before | 1.12 s | 2.12-2.28 | 4.68-4.88 | 8.72-8.73 | 9.73-9.80 | 187 MB |
  | interpreter, after | 0.53 s | 0.26 | 0.21-0.22 | 0.19-0.20 | 0.17-0.18 | 42 MB |

  So a program takes 0.2 ms once the expander is warm, where the 5,000th
  took 10. One program's expansion takes as long as before (interpreted,
  medians of 6 interleaved runs, before, before again and after, load 5.7
  to 10): 4.20, 4.16 and 3.99 s for 3,000 procedures, 773, 771 and 763 ms
  for SRFI 148's tests, 2.29, 2.29 and 2.39 s for 20,000 nested
  `let-syntax` forms, where a lookup finds the one scope that keeps
  bindings among as many that don't.

### D16. Macro-introduced top-level definitions are hygienic

- A top-level `define` (in a program, a library or the interaction
  environment) whose identifier was introduced by a macro (its scopes include
  scopes beyond the unit's top-level scope) binds a fresh cell, visible only
  to identifiers with those scopes, instead of the cell named by its symbol.
  A library exports it only if the export spec names it with the same scopes.
- Why: this is what sets of scopes (D3) already does inside bodies; without
  it, two expansions of a macro that defines a helper at top level (as
  `define-values` does) silently share one global.
- *Rejected:* by-name top-level definitions (the M3-02 shortcut).

### D17. The launcher is a GraalVM polyglot launcher

- `scheme` is built on GraalVM's launcher framework
  (`org.graalvm.launcher.AbstractLanguageLauncher`, the `launcher-common`
  library at the Truffle version, D11). That gives the standard command line
  for free: `--engine.*` and `--compiler.*` options, `--log.*`, `--inspect`
  (Chrome DevTools), `--dap` (debug adapter), `--cpusampler`,
  `--memtracer` and `--coverage` when those tools are on the module path,
  `--help`, and
  `--version`.
- With a file, it runs it as a program (D15) with the remaining arguments as
  `command-line`; `-I dir` adds to the library path; with no file, it starts
  a REPL in the interaction environment that reads until a datum is complete
  (D13's incomplete-source signal) and prints each input's values. REPL
  input is an interactive source: it runs in the interaction environment
  even when it starts with `import` (which then adds to that environment),
  and the language writes its values itself, as `write` does, one per line
  (`isVisible` is false, so Truffle doesn't print them again).
  - **Every form's values (M7-07).** The expander wraps each top-level form
    of an interactive source in a call to `%repl-write`, which writes the
    form's values as it completes and returns them, so `1 2 (values 3 4)`
    writes 1, 2, 3 and 4. A form a top-level `begin` splices counts as one;
    a definition writes nothing. The input is still one program: an error
    in one form skips the forms after it.
  - **One input (M7-07).** The REPL reads its lines with `%read-line` from
    the console input port (the initial `current-input-port`), through
    interop, so it and the Scheme code it runs share one input and its
    buffering: `(read-line)` typed at the REPL reads the next line, and the
    REPL goes on with what Scheme code leaves. Two readers each buffering
    the process's stdin would race for its bytes.
  - **Line editing (M7-07).** When stdin and stdout are a terminal, the
    context's standard input is a stream of lines read with JLine (the
    shadowed JLine 3 that `launcher-common` already needs), with editing,
    the `> ` and continuation prompts, and a history kept in
    `~/.scheme_history` (or `$SCHEME_HISTORY`; empty for none). Lines are
    read only when a reader needs one; the lines Scheme code reads have no
    prompt and stay out of the history. Ctrl-C drops the unfinished input.
    JLine's shell-like parsing is off (quotes, escapes, `!` history
    expansion), so Scheme text is taken as typed. Without a terminal, the
    path is the one tests and pipes use: no JLine, no prompts. JLine
    reaches the terminal through the FFM API, so the JVM launcher gets
    `--enable-native-access=org.graalvm.shadowed.jline`; JLine's own
    native-image configuration registers the downcalls for the native
    launcher, whose build takes the same `--enable-native-access` (M8-07:
    without it, the executable printed the JDK's restricted-method warning
    before the first prompt). The `terminal` tools test fails on any
    warning there, for either launcher.
    The REPL adds each input to the history itself once it is complete, as
    one entry however many lines it took (M8-06); JLine adds none, and a
    recalled entry shows its later lines with the continuation prompt.
  - **Interrupts (M8-06).** On a terminal, Ctrl-C while an input runs calls
    `Context.interrupt` (`Interrupter`, in the launcher), which stops the
    evaluation at its next Truffle safepoint; the REPL prints `Interrupted`
    and reads the next input in the same context. The handler is the
    terminal's (`Terminal.handle(Signal.INT, ...)`), which JLine replaces with
    its own while it reads a line, and gives back after. JLine's native
    signals are off: with them, each of those swaps unregistered the
    process's handler before registering the next, and a Ctrl-C in between
    got the JVM's default handler and ended the process (the pty test did,
    one run in three, when Ctrl-C came as `read-line` started). Instead the
    launcher registers SIGINT, SIGWINCH and SIGCONT once, through JLine's
    `Signals` (`sun.misc.Signal` by reflection, which already worked in the
    native launcher), and passes each to the terminal's handler of the
    moment. While JLine reads a line, the terminal is in raw mode (ISIG off),
    and Ctrl-C is a byte that JLine's keymap binds to its `interrupt` widget;
    JLine's "software signals", which also raise INT for that byte as its
    input thread reads it, are off (a system property the launcher sets),
    since that second interrupt of one key ended the next line read too, now
    and then (the prompt shown twice). Ctrl-C while JLine reads a line for the REPL drops the line as before,
    and while it reads one for Scheme code it interrupts the evaluation: the
    read returns an empty line once the interrupt has been submitted (its
    thread waits for the evaluation), so the evaluation stops at its next
    safepoint, at the latest when the read's primitive returns, instead of
    possibly ending first. The interrupt runs on its own thread (it waits
    for the evaluation to stop), and the REPL waits for it before reading
    again, so it never reaches the REPL's own reads. Without a terminal, SIGINT ends the
    process, as it does for a program.
    - The runtime needs nothing for it: Bytecode DSL roots poll at
      back-edges, and Truffle polls when a root returns, so a loop (a
      self tail call is a back-edge), the trampoline's tail calls, a
      recursion spilled to the heap, and `call/cc` all stop. Loops of
      primitives over data the program built don't poll, and needn't (cycles
      are detected, D9): each ends in time proportional to that data.
    - **Bignums poll (M17-10).** Their work isn't bounded so: `(expt 3
      1000000000)` is two small numbers and minutes of multiplying, and an
      interrupt sent during `(expt 3 30000000)` took effect 3.6 s later
      (`sandbox.MaxCPUTime=300ms` after 4.0 s). So our own bignum loops poll
      a safepoint (`TruffleSafepoint.poll`, as Truffle asks of a loop behind
      a `@TruffleBoundary`): `expt` before each squaring, and the division
      (D1) each 65,536 digits it multiplies, some tens of microseconds.
      One `BigInteger` call can't poll, and holds an interrupt, a limit or
      `close(true)` off until it returns. How long one takes (ms; Apple M3
      Max, GraalVM 25.6's JIT, random operands of so many bits, the best of up
      to 3 calls, a 1-minute load of 9.5 before and 7.8 after; natively about
      1.3 times as long, the gcd 1.8):

      | Bits | multiply | square | 2n / n bits | square root | gcd | to decimal |
      |--:|--:|--:|--:|--:|--:|--:|
      | 1 M | 16 | 15 | 46 | 13 | 9,210 | 67 |
      | 4 M | 133 | 117 | 347 | 95 | | 490 |
      | 16 M | 977 | 916 | 2,690 | 745 | | 3,640 |
      | 64 M | 7,740 | 6,810 | 21,000 | 6,100 | | 29,600 |
      | 256 M | 60,500 | 56,700 | | 45,900 | | |

      So a product is over within a second for operands of up to 16 million
      bits, and four times the size takes about eight times as long. At the
      range's end, extrapolated: about eight minutes for `expt`'s or `*`'s
      longest call, a product of two numbers of a billion bits, and about 20
      for a division of 2 billion bits by a billion (the JDK's: ours, which
      polls, takes divisors of up to 8,192 bits, or a quotient of up to
      1,280). The gcd, which every rational result takes, is quadratic, and
      so the longest call there is: nine seconds at a million bits, over two
      minutes at four million, and without a practical bound past that.
      - `expt` keeps its own loop for this. JDK 25's `BigInteger.pow` is one
        call for the whole power, and does the same work: it shifts the
        base's power of two and squares from the exponent's top bit, as the
        loop now does, and a poll costs nothing beside a multiplication (D1, "Powers"). Measured
        (a 1-minute load of 6.4 to 7.3): `(expt 3 30000000)` takes 2.6 s, not
        3.9; an interrupt sent after 300 ms stops it 0.14 s later (3.8 s
        before), and one sent after 1 s, in its last squaring, 1.6 s later
        (2.9 s); `sandbox.MaxCPUTime=300ms` ends the program after 0.5 s
        (4.0 s).
      - *Not taken, follow-ups:* splitting the largest products ourselves (a
        Toom-Cook step of ours above some size, polling between its parts),
        and a gcd of ours; either would bound the wait.
    - Truffle's interrupt exception isn't a `SchemeError`, so no Scheme
      handler (`guard`, `with-exception-handler`) catches it.
    - **The after-thunks an interrupt skips don't run**, unlike an uncaught
      error's (D8, M7-06). R7RS doesn't define interrupts. While an
      interrupt is in progress, Truffle throws it again at every safepoint
      the thread polls, so Scheme code can't run until the evaluation has
      left the context: an after-thunk would itself be interrupted at its
      first call or loop. And an interrupt is for code that doesn't stop,
      which an after-thunk can be. The root prompt still puts the dynamic
      environment back in its Java `finally` (parameters, handlers, the
      current ports), as after an error, and the spill depth is restored the
      same way, so the next input runs as the one before it did.
    - A Ctrl-C while an interrupt has waited a second or more (the
      evaluation is in host code that never polls, such as opening a FIFO)
      saves the history, the running input in it, and ends the process with status 130, as SIGINT's
      default action would; a quicker second Ctrl-C does nothing more.
    - With assertions on, an interrupt that lands at a Bytecode DSL root's
      return fails an assertion in Truffle (docs/upstream.md); the launcher
      runs without them.
- **Scripts (M15-04).** A file whose first line names the launcher
  (`#!/usr/bin/env scheme`, or its path) and that has the executable bit
  runs as a program: the kernel runs the launcher with the file's path and
  the arguments after it, as `scheme file arg...` would, so `command-line`
  is the same. Nothing in the launcher changes; the reader skips the line.
  R7RS has no such line: `#!` starts a directive, and §2.1 defines two,
  `#!fold-case` and `#!no-fold-case`. SRFI 22 is not applicable (D21), but
  this is its useful part.
  - **What is skipped:** the first line of program text, when the text
    starts with `#!/` or `#! ` (a space), up to the line's end (`\n` or
    `\r`), as a line comment. Only there: anywhere else, and at the start
    with anything else after the `#!`, `#!` starts a directive as before,
    so a `#!fold-case` first line folds case, and `#!foo`, or `#!/...` on
    the second line, is still an unknown directive (a syntax error in
    program text, D8). The reader modes' directives (M15-73's
    `#!curly-infix`, M15-74's) are names, never skipped.
  - **Program text, not data.** The rule is the reader's, for text read as
    code (`Reader.forSource`, which the expander reads every source with):
    the file the launcher runs, a file `load` reads, a library's file and
    the files it `include`s, a REPL input, and a source an embedder
    evaluates. So a loaded file or a library can start with the line too,
    and run on its own as a script. `read` on a port doesn't skip it: data
    is read as R7RS writes it, and a port's `#!/` is a read error, as
    before.
  - **Locations:** the line is skipped, not removed, so the next one is
    line 2, and an error there is located at line 2 (D13: a section is an
    offset into the source's text).
  - **Others.** SRFI 22's grammar has `#!` and a space; the common rule adds
    `#!/`, which is what a kernel's `#!` line starts with. Chez Scheme
    ignores a script's first line when it starts with `#!` and a space or
    `/`, as we do; Gauche, a line that starts so at the beginning of a file
    or of any port (`read` too). chibi-scheme 0.12 (checked) and CHICKEN
    take `#!` followed by whitespace or `/` as a line comment anywhere, in
    every reader. A script's first line therefore reads the same in chibi
    and here (a `tests/diff` program); text with `#!/` elsewhere, or read
    from a port, differs, and stays an error here, as R7RS's syntax has it.
- **The evaluation thread.** The launcher creates, uses and closes its
  context on a thread of its own with a 256 MB Java stack
  (`EvaluationThread`), and the launcher's thread waits for it and takes
  over what it throws (an exit status, as the framework's
  `AbortException`). Deep non-tail recursion stays on the Java stack until
  it has used most of the thread's (the stack-depth spill, M8-01), and a
  spilled frame costs about 1 KB and 240 ns, so a thread with a 1 or 2 MB
  stack (a JVM's default) spilled most of a recursion tens of thousands
  deep: `ack(3,12)` (32,765 deep) steady went from 24.6 s to 2.4 s. Everything
  around evaluation runs on that thread: the REPL and its reads (JLine's
  terminal reads, which Ctrl-C interrupts, are that thread's), `exit`
  statuses, stdin, the tools, and the native launcher's pre-initialized
  context, which `Context.Builder.build` takes over there.
  - *Unless a size is given.* A stack size given to the VM (`-Xss` or
    `-XX:ThreadStackSize`, also through `JDK_JAVA_OPTIONS` or
    `JAVA_TOOL_OPTIONS`), read from `RuntimeMXBean.getInputArguments`, keeps
    evaluation on the launcher's own thread, which has that stack, as before:
    the spec and space tests run the launcher with `-Xss256k`, so that
    their deep recursions still spill (rule 4). `--stack-size=<size>` (or
    the native launcher's `--vm.Xss<size>` or `--vm.XX:StackSize=<size>`,
    which `SchemeMain` reads: the native launcher's isolate, a shared
    library's, reports no input arguments) sets the evaluation thread's
    stack, and `--stack-size=default` evaluates on the launcher's thread
    (the JVM's default stack; the native launcher's is the thread its C part
    created the isolate on: the main thread on Linux, and on macOS a thread
    of its own with the main thread's stack size, typically 8 MB;
    `launcher.cc`'s `setstacksize`). If the system won't reserve the stack (a limit on
    address space), the launcher evaluates on its own thread. `SchemeMain.run`
    (in-process, for tests) evaluates on its caller's thread.
  - *The runtime is told the size.* On its own thread the launcher passes
    the size it created the thread with as `scheme.StackSize`, so the
    runtime doesn't measure the stack ("Stack-depth spill"); on the
    launcher's thread (`-Xss`, `--stack-size=default`), whose size it
    doesn't know, it passes nothing, and the runtime measures it.
  - *Why 256 MB.* A stack's address space is reserved when its thread starts,
    and only the pages a recursion reaches take memory. The spill limit
    uses no more than 64 MB of a thread's stack (56 MB, less the reserve),
    so a larger stack gains nothing today (256 MB and 1 GB measured alike).
    The rest is margin. (It was what kept a recursion through `apply` from
    overflowing the native launcher's stack while it ran at Truffle's first
    tier, until native calls checked the stack's real depth, "Stack-depth
    spill".) 256 MB is the size M8-01 measured `ack` with.
  - *What it costs.* Until the launcher passed the size, the stack's
    measurement touched its 64 MB the first time a recursion was
    more than about 50 interpreted calls deep, and they stayed resident.
    Medians of interleaved runs on an Apple M3 Max shared with other jobs
    (wall time, peak RSS; "before" is `main`, or for the native launcher
    `--stack-size=default`, which runs as before), when the launcher first
    evaluated on its own thread:

    | | Before | After |
    |---|---:|---:|
    | A hello-world program, native (30 runs) | 11 ms, 20 MB | 11 ms, 20 MB |
    | A hello-world program, JVM (20 runs) | 387 ms, 354 MB | 402 ms, 360 MB |
    | A program that recurses 100 deep, native (10 runs) | 41 ms, 29 MB | 55 ms, 85 MB |
    | A program that recurses 100 deep, JVM (20 runs) | 422 ms, 363 MB | 467 ms, 442 MB |

    ecraven's programs at M8-01's counts, 3 processes each (`divrec` 6; `ack` 3
    iterations, the others 5), the steady iterations' median, and peak RSS:

    | | JVM before | JVM after | Native before | Native after |
    |---|---:|---:|---:|---:|
    | `ack` (1, `ack(3,12)`) | 24.6 s, 4.5 GB | 2.4 s, 1.5 GB | 20.4 s, 381 MB | 1.8 s, 146 MB |
    | `divrec` (100000) | 356 ms | 360 ms | 354 ms | 338 ms |
    | `primes` (1000) | 115 ms | 116 ms | 81 ms | 86 ms |

    `divrec` (500 deep) and `primes` (about 1,000) already fit in the old
    stacks, so only their RSS changed (60 to 90 MB more, the measurement).
    With the size passed, nothing is measured, and the RSS is back. Medians
    of 21 interleaved runs (15 for `ack(3,12)`, three iterations each, the
    steady ones' median); "before" measures (`main` after #139), "after" is
    the same code with the size passed; machine load 10 to 12. The spill
    limit is the same either way (56 MB), so beyond the measurement's few
    tens of ms, `ack`'s difference in time is noise:

    | | Native before | Native after | JVM before | JVM after |
    |---|---:|---:|---:|---:|
    | A hello-world program | 16 ms, 20 MB | 15 ms, 20 MB | 438 ms, 351 MB | 448 ms, 374 MB |
    | A program that recurses 100 deep | 56 ms, 89 MB | 14 ms, 21 MB | 469 ms, 458 MB | 400 ms, 376 MB |
    | `ack(3,12)`: run, peak RSS | 5.6 s, 184 MB | 4.6 s, 73 MB | 8.9 s, 1.59 GB | 7.5 s, 1.69 GB |
    | `ack(3,12)`: steady iteration | 1.86 s | 1.48 s | 2.59 s | 2.17 s |

    The JVM's RSS is mostly its heap, and varies by tens of MB from run to
    run. Where the measurement still runs, it is faster (the probe catches
    its overflow at the bottom, "Stack-depth spill"): the 100-deep program
    with `-Xss64m` took 987 ms on the JVM before, 558 ms after; with
    `-Xss16m`, 702 and 593 ms; in the native launcher, 40 to 43 ms before,
    20 to 23 ms after.
  - Native image honours `Thread`'s stack size argument: on a 256 KB
    thread the native launcher spills as the JVM does.
- **The JIT warm-up (M8-03).** With a program file and the JIT on, on the
  JVM, with 4 or more processors, the launcher starts a daemon thread
  (`scheme-warm-up`) that creates a context of its own (its own engine, no
  I/O, none of the command line's options) and runs `SchemeMain.WARM_UP`: a
  procedure of the common operations (calls, a closure, fixnum and flonum
  arithmetic and comparisons, pairs, vectors), called 2,000 times, so that
  it gets compiled. It starts once the program's context is initialized and
  runs on another core while the evaluation thread reads, expands and runs
  the program; the JVM doesn't wait for it. Starting after the program's
  context keeps that the process's first context: the one that takes a
  pre-initialized context (M8-07) and reports on its error stream what
  became of the build-time prelude image (M7-05), which a warm-up started
  with the launcher took. `--engine.Compilation=false` (as an option or a
  `polyglot.engine.Compilation` system property), the native launcher (whose
  compiler's graphs are built into the image) and the REPL go without.
  - *Its close and the JVM's exit.* The warm-up closes its context when it
    ends, under a lock that the evaluation thread takes once the program
    has run, and after which it is left open: a close that met the JVM's
    exit made Truffle's shutdown hook flush the closed engine's log handler,
    which printed `AssertionError: The log handler is closed.`
    (docs/upstream.md, "An engine that closes as the JVM exits"). The
    program's thread waits at most for a close in progress.
  - *Why.* A process's first Truffle compilations are slow: 30-140 ms each
    for procedures that take 2-3 ms once a few others have been compiled (the
    compiler parses and caches, once per process, the interpreter's methods
    it partially evaluates), and the interpreter's own host code starts in
    HotSpot's interpreter. A benchmark's first iteration ran in the
    interpreter while that happened: in the M7 report the first run was 2.4
    times the steady state (geometric mean). Compilation traces of the first
    iteration of 24 programs showed few invalidations (0 to 13 a program:
    argument and return type profiles, local tags, splits), so deopts aren't
    the gap; the time until compiled code runs is.
  - *What it gives.* On 24 of ecraven's programs at the report's counts
    (0.1 times their own, `-Xmx2g`, 3 iterations in a fresh JVM, as
    `bench-report` runs them; 3 interleaved rounds, the medians; an Apple M3
    Max shared with other agents, load 9-11, runs above 10 dropped), against
    `main`: the first iteration's geometric mean 0.918 times (`sumfp` 0.48,
    `fft` 0.63, `chudnovsky` 0.74, `string` 0.80, `maze` 0.85, `parsing`
    0.86), the steady state's 0.993 times, and the whole process's wall time
    0.969 times. Started with the launcher instead (before the program's
    context), it measured 0.905, 0.991 and 0.957. A hello-world program
    takes about 10 ms longer (455 ms against 444, medians of 41 interleaved
    runs), the warm-up's start as it ends. The second context costs memory
    while it lives: a program that runs 2 s peaks about 80 MB higher (487 MB
    against 407), a hello-world program no higher.
  - *What startup pays for the evaluation thread and the warm-up
    (M9-02).* M8's threshold re-measure found `bench-check`'s `startup`
    1.08 times its M7-03 baseline (412.8 ms against 380.7). Those were two
    measures made on different days. Interleaved on one day it is 1.035
    times. The setup was `bench-check`'s way: 9 launcher runs a JVM, the
    median wall time, Bazel's GraalVM, 7-8 rounds, load 4-6. M7-03's jars
    with G1, the collector then, took 363 ms, and `main` at `47fc603` with
    the serial one took 376 ms. With the same collector for both it is
    1.04 times (360 against 376 ms, serial). Bisected (serial, 8 rounds,
    load 5-9, single runs spread up to 450 ms), the steps are the
    evaluation thread (#139 and #142, together about 13 ms, above) and this
    warm-up (#143, about 10 ms, as measured here). The serial collector
    (#157) gave a few ms back. Both are accepted for what they give: deep
    recursion on a large stack, and the first iteration's 0.92 times.
  - *Rejected:* running the warm-up on the evaluation thread before the
    program: the first run fell further (0.84-0.87 times), but by moving
    work before the harness's timer: it took 85-140 ms of that thread, a
    hello-world program went from about 370 to 480 ms, and whole processes
    took as long as before or longer. Truffle engine options as launcher
    defaults: `OSRCompilationThreshold` 10,240 instead of 100,352 (a long loop
    in a procedure entered once is OSR-compiled sooner: `sumfp` 0.61 times,
    `fft` 0.83, the geometric mean 0.985), with `FirstTierCompilationThreshold`
    100 (0.975): small, and they are experimental options, which the
    launcher could set only by accepting every experimental option without
    `--experimental-options` (not so: M17-02 decides the second on its own,
    "The first tier's threshold" below). `CompilerThreads=12` (1.14 times, on a shared
    machine), `MultiTier=false` (1.22 times first, 1.37 steady),
    `Mode=latency` (first tier only, no splitting: it gives up the steady
    state). A larger warm-up (20,000 calls of two procedures, to reach the
    second tier too) did less (0.955 times against 0.925): it holds a core
    longer.
  - *Its host profile.* The warm-up runs the interpreter's host code in the
    program's JVM, so HotSpot can compile a method from the warm-up's profile
    before the program uses it its own way. A Java loop that the warm-up never
    iterated, entered once by the program for a long time, then couldn't be
    OSR-compiled: the trampoline's loop, which made `cpstak`'s first iteration
    five times as slow (72 s instead of 15) until it became a Truffle loop
    ("Calls and tail calls"). It was the only program found: across 31 others
    (the 24 above, `takl`, `graphs`, `ack`, `divrec`, `primes`, `nqueens`,
    `destruc`; 2 interleaved rounds, the warm-up on against off), none had a
    slower first iteration beyond noise, and the warm-up's geometric means were
    0.947 times (first iteration), 1.006 (steady state) and 0.975 (whole
    process).
- **The first tier's threshold (decided in M17-02).** The JVM launcher runs a
  program with `engine.FirstTierCompilationThreshold` 100, not Truffle's
  400: a procedure is compiled at the first tier after 100 calls and loop
  iterations. The user's own value, given as the option or as its system
  property, takes its place. The warm-up's engine has it too.
  - *Why now.* M8-03 rejected it (above) for two reasons, and M17-02 has new
    evidence on both. It is no longer lost in the noise: on M17-01's 37
    programs (bench/README.md "Where the first iteration goes"; the
    report's counts, `-Xmx2g`, 3 iterations in a fresh JVM, an Apple M3 Max
    shared with other agents, runs whose 1-minute load passed 10 left out),
    in two sessions of 2 interleaved rounds each with an A/A pair, the first
    iteration's geometric mean was 0.956 and 0.955 times the mean of the
    pair's (standard errors over the programs 0.017 and 0.011; against
    either build of the pair, 0.947 to 0.968), where the pair's builds were
    1.002 and 1.025 times one another. 27 of 37 programs and 31 of 35 were
    faster. The steady state was 0.982 and 1.001 times (the pair's 1.008 and
    0.992), the whole process 0.983 and 0.981 (1.005 and 1.003) and the peak
    RSS 1.002 and 1.007 (1.002 and 1.006), at a load of 5.6-10.0 and
    7.3-10.0.
  - *What it gives, as the launcher sets it.* Against the `main` it was
    built on, the same programs and way of measuring (3 rounds, 307 runs at
    a load of 7.7-10.0, 26 left out): the first iteration 0.963 times the
    mean of the A/A pair (standard error 0.009; 0.973 and 0.962 against
    each build, which were 1.010 times one another), 28 of 36 programs
    faster (`nucleic` 0.84, `simplex` and `maze` 0.90, `puzzle` 0.90), the
    steady state 1.002 (0.006), the whole process 0.983 (0.006) and the
    peak RSS 1.000 (0.005). A hello-world program takes as long: 296.4 ms
    against 298.4 and 294.9 (medians of 25 rounds, load 7.5-7.7).
  - *It opens no other option.* `--experimental-options` is checked by
    GraalVM's launcher as it parses the command line
    (`Launcher.parsePolyglotOption`), not by the engine: the context it
    builds has `allowAllAccess(true)`, which allows them. A launcher sets a
    default of its own in the options it hands that context, which GraalVM
    documents for this (`AbstractLanguageLauncher.preprocessArguments`:
    *"`polyglotOptions.put()` can be used to set launcher-specific default
    values when they do not match the OptionKey's default"*). An
    experimental option on the command line still needs
    `--experimental-options`. That it is experimental means that a GraalVM
    release may rename it: the launcher then fails to start, which every
    test that runs it shows.
  - *Only where Truffle compiles.* Truffle's fallback runtime
    (`-XX:-EnableJVMCI`, `-Xint`) rejects the engine's compilation options,
    so the launcher doesn't set it there. Nor in the native launcher, whose
    first iteration it didn't change: 0.994 times, the A/A pair's 0.988.
  - *Embedders* keep Truffle's threshold unless they set the option.
  - *Rejected:* the same from the language, for every engine, which counts a
    procedure's interpreted calls in its prologue and reports the missing
    ones at the 100th (`LoopNode.reportLoopCount`): 0.986 times the pair's
    mean (standard error 0.010), and 0.965 (0.012) at the 20th, with the
    steady state 1.017. It counts only calls, not loop iterations, and
    Truffle scales its own threshold with the queue's load, but not what a
    language reports.
- **Shorter first iterations: what else M17-02 measured.** The candidates
  M17-01 ranks (bench/README.md "M17-02's candidates, ranked"), against
  `main` on its 37 programs at the report's counts (`--scale 0.1`,
  `-Xmx2g`), 3 iterations in a fresh process, 2 rounds unless it says
  otherwise, interleaved in a rotating order with an A/A pair; an Apple M3
  Max shared with other agents, runs whose 1-minute load passed 10 left
  out. Each cell is four geometric means of the programs' median ratios:
  the first iteration, the steady state, the whole process, the peak RSS.
  None but the first tier's threshold (above) is faster by more than its
  A/A pair differs, so none is kept.

  | Change | JIT | JIT, A/A | Native | Native, A/A | Load |
  |---|--:|--:|--:|--:|--:|
  | The warm-up runs 71 of `continueAt`'s handlers, not 42 (3 rounds) | 1.025, 1.018, 1.012, 1.005 | first 0.993 | – | – | 5.4-9.7 |
  | libgraal compiles what the profile never saw, not a trap (`-Djdk.graal.RemoveNeverExecutedCode=false`) | 1.030, 1.015, 1.005, 0.998 | 1.018, 0.996, 1.005, 0.991 | – | – | 5.6-10.0 |
  | `@InliningCutoff` on `MakeTailCall`, `MakeClosure` and `RestList` | 1.010, 0.987, 1.016, 0.999 | the same pair | – | – | 5.6-10.0 |
  | Small leaf procedures inlined at the first tier (`RootNode.isTrivial`) | 1.021, 0.988, 1.094, 1.011 | 1.002, 1.008, 1.005, 1.002 | 1.041, 1.012, 1.073, 1.020 | 0.988, 1.008, 0.994, 0.995 | 5.6-10.0 |
  | First-tier code calls the trampoline, which stays in Java | 1.009, 0.992, 1.078, 1.004 | the same pair | 1.082, 1.050, 1.129, 1.004 | the same pair | 5.6-10.0 |
  | `LastTierCompilationThreshold` 2,000, not 10,000 | 1.035, 0.997, 1.070, 1.015 | the same pair | 1.050, 1.038, 1.088, 1.025 | the same pair | 5.6-10.0 |
  | On-stack replacement after 10,240 back edges, not 100,352 | 0.996, 1.010, 1.001, 0.998 | 1.012, 1.015, 1.008, 0.995 | 1.008, 0.992, 0.999, 1.018 | 1.005, 0.990, 0.992, 1.001 | 4.8-9.9 |

  - *The host's warm-up.* HotSpot compiles `continueAt` again at each
    handler its profile hadn't seen, but a wider profile makes the one
    compilation it starts from larger (3,824-8,262 nodes after inlining,
    24-182 ms), and the program waits for that one.
    `CompileThresholdScaling` 0.1 and 0.3 for `continueAt` were 1.080 and
    1.078 on 14 of the programs (A/A 1.016).
  - *First-tier code.* It inlines nothing, so each site's trampoline
    (its caches' calls and its loop) is a fifth of its graphs, and the
    prologue's release of the caller's arguments a loop in every one. With
    the trampoline behind a boundary `scheme`'s first-tier code is 304 kB,
    not 493, and takes the compiler 1.07 s, not 1.66, but its first
    iteration isn't shorter. The boundary must let an exception leave the
    compiled code (Truffle's default): with an edge for it, each site's
    handler, `raiseHere` with trampolines of its own, is compiled too, and
    the code is larger than before (554 kB).
  - *Trivial procedures.* Of at most six expressions, with no call and no
    loop. In `compiler` the first tier inlined 469 calls and compiled 421
    procedures, not 456. Graal's limit for a trivial root is 500 nodes
    after partial evaluation, and it warns on the program's standard error
    past it, which the release's loop made every one do.
  - *On-stack replacement.* The language can bring it forward without an
    option, by reporting back edges when a loop starts
    (`BytecodeOSRNode.pollOSRBackEdge`). It shortens the loops M17-01
    names on the JVM (`array1` 0.88 times, `wc`, `cat` and `fft`
    0.89) and nothing else; 4,096 and 2,048 back edges gave the 37
    programs 0.993 and 0.983 (A/A 1.018), and natively ten programs of
    loops 0.988 and 0.985 (4 rounds, A/A 1.006, load 3.9-4.8).
  - *The queue.* On the 14 programs that queue most (2 rounds, load
    3.1-10.0), against each build of the A/A pair, whose first iterations
    were 0.961 times one another on the JVM and 1.019 natively:
    `Splitting=false` 0.998 and 0.940 on the JVM, 0.982 and 0.994 natively;
    `TraversingQueueFirstTierBonus=1` 1.027 and 0.981, 1.052 and 1.069;
    `CompilerThreads=10` 1.030 and 0.984, 1.031 and 1.047, with 1.18 and
    1.32 times the memory. Without splitting
    `scheme`'s native first iteration, which GraalVM 25.6's splits made
    longer (M14-14), is 0.87 times as long and its steady state 1.19 times
    (3 rounds, load 9.3-10.0).
  - *Not measured:* fewer invalidations, whose upper bound (0.98 on the
    JVM, 1.00 natively, all of them gone) is within an A/A pair's spread,
    and the native launcher's exit, which takes 2 ms (M17-01).
- **The collector (M8-05).** The JVM launcher (`bazel-bin/scheme`, and so the
  benchmark harness, which runs it) starts the JVM with the serial collector,
  `-XX:+UseSerialGC`, unless its JVM options already choose one (`tests/harness/harness.py`,
  `launcher_gc_vm_args`: the JVM refuses to start with two; `JDK_JAVA_OPTIONS`
  counts, and so do its `--vm.` options, "VM options" below). The native
  launcher uses it by default too: it is native-image's
  default (CE has no other but Epsilon), and a build flag chooses another
  ("The native image's collector", below). An embedder chooses its own JVM's.
  - *Why.* Measured on 24 of ecraven's programs at the report's counts (0.1
    times their own, `-Xmx2g`, 3 iterations per JVM; 2 interleaved rounds,
    the medians; an Apple M3 Max shared with other agents, runs whose load
    passed 10 dropped), against G1, the JVM's default:

    | Collector | First iteration | Steady state | Peak RSS |
    |---|--:|--:|--:|
    | Serial | 0.82 | 0.82 | 0.70 |
    | Serial, compact object headers | 0.82 | 0.78 | 0.69 |
    | Parallel (25 programs, its own rounds) | 0.94 | 1.00 | 0.71 |
    | G1, compact object headers | 0.97 | 1.08 | 0.74 |

    (geometric means of the ratios). With the serial collector `paraffins` took
    0.30 times as long, `tak` 0.42, `mperm` 0.49, `graphs` 0.54, `lattice`
    0.68, `nqueens` 0.73 and `mazefun` 0.75; `nboyer` 1.73 times (its young
    collections copy hundreds of MB of survivors on one thread: 6.4 s of
    pauses against G1's 0.7) and `earley` 1.06; the rest within 10%. Most of
    the gain isn't in the pauses: `tak` and `graphs` spent 36 ms and 600 ms
    collecting with either, and ran 2.0 against 4.9 s and 2.1 against 3.8 s;
    the parallel collector, whose write barrier is the serial one's, ran them as slowly as G1 (5.0 s, 3.9 s), so what makes the
    difference is something of the serial collector's own that these
    measurements didn't isolate (its TLABs, GC threads, compressed-oop and
    class-pointer modes and the CDS mapping were ruled out). `paraffins`
    collected for 115 ms against G1's 1.5 s: the serial young generation, a
    third of the heap, holds its radicals until they are promoted, where G1
    and the parallel collector resized theirs and copied them repeatedly.
    A hello-world program starts in the same time (476 against 448 ms on a
    loaded machine, 7 runs each).
  - *Rejected:* compact object headers (`-XX:+UseCompactObjectHeaders`,
    which make a pair 16 bytes instead of 24): with G1 they were slower
    (`paraffins` 2.0 times, `peval` 1.5, `sboyer` 1.3, `nboyer` 1.3), with
    the serial collector 5% faster overall but slower on `nboyer` and
    `earley`, and the JDK's class-data-sharing archive is built without
    them, so the JVM starts without it: a hello-world program took 682 ms
    against 476. The parallel collector: as fast as G1, 30% less memory,
    none of the serial collector's gains. G1 stays what an embedder's JVM
    uses unless it chooses otherwise, and a program with a large live
    heap and a high allocation rate (`nboyer`) can choose it back
    (`JDK_JAVA_OPTIONS=-XX:+UseG1GC`).
    - *Since the AOT cache (#188), start-up no longer decides it* for
      `bazel-bin/scheme`: a cache holds the JDK's classes too, and one
      trained with the flag maps with it. A hello-world program (the `java`
      command `bazel-bin/scheme` runs, 21 interleaved runs, medians, an
      Apple M3 Max at a load of 5-7, `main` at `74d5b76`): 128 ms with the
      serial collector and the build's cache; 129 ms with compact headers
      and a cache trained the same way with them (`-XX:AOTCacheOutput`, on
      `bazel/aot-training.scm`); 341 ms with compact headers and no cache.
      What was left of the rejection was the steady state, measured at M8-05
      without the AOT cache and with 12 host compiler threads: 5% faster
      overall with the serial collector, slower on `nboyer` and `earley`
      (re-measured at M11-10, below). Until the launcher asked the JVM
      ("The AOT cache", "Which JVM options it takes"),
      `--vm.XX:+UseCompactObjectHeaders` on `bazel-bin/scheme` was given the
      build's cache all the same, which the JVM then refused (*"The AOT
      cache's UseCompactObjectHeaders setting (disabled) does not equal the
      current UseCompactObjectHeaders setting (enabled)"*, with `-Xlog:aot`),
      silently: the program started with no class sharing (346 ms in the
      same runs). It now starts without the cache, and no faster: GraalVM CE
      25.5's JDK has no class-sharing archive for compact headers either
      (`lib/server/` has only `classes.jsa`), so with them the JVM shares no
      classes whatever the launcher passes.
    - *Re-measured with the AOT cache (M11-10), and still rejected.* 36 of
      ecraven's programs (M8-03's 24, and 12 that allocate the most:
      `paraffins`, `tak`, `mperm`, `graphs`, `conform`, `nqueens`,
      `mazefun`, `equal`, `sboyer`, `earley`, `nboyer`, `gcbench`) at the
      report's counts (0.1 times their own, `-Xmx2g`, 3 iterations in a
      fresh JVM), with the launcher's options (the serial collector, 4 host
      compiler threads) and each with an AOT cache trained its own way, as
      the build trains it, on `bazel/aot-training.scm` (`-XX:AOTMode=on`,
      so a run that couldn't use its cache would have stopped; each cache
      refuses the other's flag, `--dry-run` showed). Three configurations
      in a rotating order, 3 rounds: without the flag twice (the A/A noise
      floor) and with it; an Apple M3 Max shared with other agents, the
      1-minute load 3.3-9.9 at every run's start and end (3 runs that ended
      above 10 ran again); `main` at `f87a06d`. Geometric means of the
      medians' ratios, with the flag against without (A/A in brackets):

      | Programs | First iteration | Later, best | Later, mean | Whole process | Peak RSS |
      |---|--:|--:|--:|--:|--:|
      | All 36 | 0.997 (1.004) | 0.954 (0.994) | 0.998 (0.997) | 0.998 (1.002) | 0.978 (1.003) |
      | Without `paraffins`, `mperm` | 0.996 | 1.027 | 1.021 | 1.009 | 0.987 |

      The steady state's gain is two programs' collections. With smaller
      objects `mperm` collects 4 times instead of 5 (880 ms of pauses
      against 1,660; its later iterations' mean 0.53 times), and `paraffins`
      2 times instead of 3, which leaves its third iteration without a
      collection (63 ms against 290) and its second with one (466 ms against
      315: the mean 0.87). Elsewhere the flag costs 2-3%: `earley` 1.30 times
      in every round (one run each with `-Xlog:gc*`: its full collections
      fall where 670 MB is live instead of 200, and take 1.3 s each against
      0.3; its young collections leave less and take longer: the fourth
      698 MB to 202 in 164 ms, against 737 to 268 in 145), `peval` 1.15,
      `equal` 1.10, `parsing`'s mean 1.18, `sum1` (30 ms an iteration)
      1.39. `nboyer`, M8-05's loser, is 0.89 times, its peak
      RSS 0.85; the median peak RSS is the same (1006 MB against 1004 and
      1012). Start-up is the same (31 interleaved runs of the `java` command
      `bazel-bin/scheme` runs, medians, load 4.3-4.7): `--version` 85.2 ms
      and 139.5 MB against 84.8-84.9 ms and 139.6 MB, a hello-world program
      126.7 ms and 167.6 MB against 125.4-126.1 ms and 167.3-167.4 MB. So it
      wins neither the report's number (the first iteration) nor whole
      processes, and costs most programs' steady state: the launcher leaves
      the flag to the JVM's default (off), and
      `--vm.XX:+UseCompactObjectHeaders` still runs without the build's
      cache ("Which JVM options it takes").
- **The launcher's JVM: memory and start-up.** Besides the collector, the
  JVM launcher starts its JVM with 4 host compiler threads, its own output
  on standard error and off ("The VM's output", below) and, for
  `bazel-bin/scheme`, an AOT cache (`tests/harness/harness.py`:
  `launcher_vm_args`, `Runtime.launcher`). Each is left out when the JVM
  options (the command's, `JDK_JAVA_OPTIONS`, `JAVA_TOOL_OPTIONS`) set it
  themselves, as for the collector; `//tests:launcher_vm` checks each.
  - *Where the memory went.* A hello-world program on an Apple M3 Max with
    128 GB (16 cores) peaked at about 340 MB of RSS (`ru_maxrss`, which counts
    the shared libraries' pages too) and 327 MB of physical footprint
    (`vmmap --summary`, at its end). Of that, the Java heap was about 65 MB:
    the serial collector's young generation is a third of the initial heap, a
    64th of the machine's memory (682 MB here), so the program runs without a
    collection, and the heap's pages it touches are the ones it allocates,
    65 MB as it starts (with `--engine.Compilation=false` too). That isn't the
    heap's *used* figure, which said 250-260 MB at exit (`-Xlog:gc*`): most of
    that is thread-local allocation buffers handed out and never filled. A
    thread's first buffer is about a 50th of the young generation's eden,
    11 MB here, and every thread that allocates anything takes one, compiler
    threads included. A buffer's pages are touched only as objects fill it, so
    the heap's resident pages (`vmmap -w`, in the heap's address range from
    `-Xlog:gc*`, with compilation off and the program waiting at its end)
    were 62 MB, about what the used figure is with `-XX:-UseTLAB` (64.6 MB). Of the 65 MB (JFR's allocation events, with small fixed
    buffers: `-XX:-ResizeTLAB -XX:TLABSize=16k`), the JDK loading 2,100
    classes from the jars took about half (`ModuleReader.read` reads each
    class into a 16 KB buffer, then copies it), linking lambdas and other
    `invokedynamic` call sites 13 MB (8 MB of it the 310 lambdas of the 283
    primitives' `PrimitiveSpec`s, which the first context linked, in about
    30 ms, until the primitives' registry had none: below), and the engine, the context and the prelude image's restore most
    of the rest. The AOT cache (below) brings those classes and lambdas
    linked: with it the program allocates 8 MB as it starts (the used figure
    with `-XX:-UseTLAB`; 10 MB of the heap is resident, the cache's archived
    objects included), though the used figure says 131 MB. JFR can't measure
    that case: a recording started with the JVM (`-XX:StartFlightRecording`)
    makes it refuse the cache. The JVM's own memory
    (`-XX:NativeMemoryTracking`) was 70 MB: code cache 16, metaspace 16, the
    JDK's CDS archive 14, arenas 8. The Graal compiler's (libgraal, which
    compiles the host's Java as well as Truffle's) is outside it: each JVMCI
    compiler thread has its own libgraal isolate
    (`JVMCIThreadsPerNativeLibraryRuntime=1`), with a 16 MB eden and the free
    chunks it keeps, and the JVM had started 7 of its 12 host compiler threads
    as JVMCI threads before the program ended: with a 32 MB young generation
    (`-Xmn32m`) the heap was 35 MB and the footprint still 290 MB. Thread
    stacks were 2 MB (the evaluation thread's 256 MB is address space). So a
    smaller young generation (rejected below) wouldn't make starting smaller:
    with both levers below, a hello-world program's footprint is 107 MB, 10 MB
    of it the heap (21 interleaved runs, the medians). In a benchmark (`fib`,
    `-Xmx2g`) the young generation (630 MB touched) is most of the 760 MB
    footprint.
  - *Where a benchmark's memory goes (M14-01).* The report's median peak
    RSS was 954 MB (`docs/benchmarks.md` at `21be262a34b8`; `primes` and
    `ctak` are the median), the native launcher's 189. Measured for `primes`,
    `fib`, and the four programs that keep the most alive (`earley`,
    `nboyer`, `mperm`, `paraffins`), at the report's counts and 3 iterations
    in one process (`bench/postlude.scm`, as the report runs them), each
    five ways: `bazel-bin/scheme` as a user runs it (no maximum heap, the AOT
    cache) and with `--vm.Xmx2g`; the report's JVM (`-Xmx2g` and no AOT
    cache: `--vm.Xshare:auto`); and `bazel-bin/scheme-native` without and
    with `--vm.Xmx2g`. Built at `6893f7a` (GraalVM 25.6), on the report's
    machine (Apple M3 Max, 16 cores, 128 GB), shared with other agents'
    builds and benchmarks: the 1-minute load was 7 to 245 (9 to 170 for
    four runs in five), which stretches
    the times (not used here) far more than the memory. Peak RSS is
    `wait4`'s `ru_maxrss`, as in the report (5 runs of each, the
    median and the range).
    Where it goes is from 2 more runs of each with Native Memory Tracking
    (`-XX:NativeMemoryTracking=detail`), a GC log (`-Xlog:gc*`) and
    `vmmap -w` snapshots every half a second or so (each took 1-4 s at that
    load): every region a snapshot lists is classed by its address, as the
    Java heap (its range from `jcmd GC.heap_info`), a region NMT reserved
    (the map of `jcmd VM.native_memory detail`, by NMT's category), a
    libgraal isolate (outside both: each isolate maps libgraal's image heap
    from `libjvmcicompiler.dylib`, then reserves 32 GB of address space for
    its own heap), malloc's zones, thread stacks, or a library's text and
    data. The system libraries in the shared cache are left out, as
    `ru_maxrss` leaves them out. Each run's snapshot with the most resident
    memory came within 0.2-4.5% below its `ru_maxrss` (`fib` 6-9%, and one
    `mperm` run 17%: their peaks last under a second). The medians of the
    two (MB):

    | Program, launcher | Peak RSS | Java heap (touched) | libgraal (isolates) | Classes | Code, GC | malloc | Libraries, stacks |
    |---|--:|--:|--:|--:|--:|--:|--:|
    | `primes`, JIT | 928 (910-939) | 557 | 269 (8-9) | 33 | 9 | 20 | 30 |
    | `primes`, JIT, `-Xmx2g` | 928 (915-936) | 558 | 267 (8-9) | 32 | 7 | 18 | 30 |
    | `primes`, report's JVM | 934 (921-945) | 554 | 265 (8-9) | 30 | 12 | 27 | 31 |
    | `primes`, native | 154 (146-160) | 73 | 64 (1) |  |  | 2 | 15 |
    | `primes`, native, `-Xmx2g` | 154 (144-164) | 74 | 62 (1) |  |  | 2 | 15 |
    | `fib`, JIT | 831 (826-851) | 556 | 150 (6-8) | 32 | 6 | 16 | 28 |
    | `fib`, JIT, `-Xmx2g` | 825 (816-837) | 557 | 161 (6-8) | 32 | 8 | 17 | 29 |
    | `fib`, report's JVM | 838 (824-873) | 557 | 200 (8) | 30 | 12 | 25 | 29 |
    | `fib`, native | 103 (79-109) | 55 | 31 (1) |  |  | 2 | 14 |
    | `fib`, native, `-Xmx2g` | 91 (88-102) | 34 | 31 (1) |  |  | 2 | 14 |
    | `earley`, JIT | 4,502 (4,453-4,633) | 3,518 | 66 (2-5) | 30 | 17 | 47 | 26 |
    | `earley`, JIT, `-Xmx2g` | 2,348 (2,280-2,385) | 1,952 | 231 (5-9) | 33 | 12 | 54 | 29 |
    | `earley`, report's JVM | 2,420 (2,393-2,446) | 1,962 | 176 (4-9) | 29 | 15 | 52 | 28 |
    | `earley`, native | 3,407 (2,810-3,801) | 3,083 | 92 (1) |  |  | 11 | 14 |
    | `earley`, native, `-Xmx2g` | 1,520 (1,433-1,631) | 1,393 | 76 (1) |  |  | 9 | 14 |
    | `nboyer`, JIT | 2,288 (1,589-2,530) | 1,552 | 306 (7) | 28 | 9 | 50 | 27 |
    | `nboyer`, JIT, `-Xmx2g` | 2,171 (2,082-2,387) | 1,975 | 145 (5) | 30 | 10 | 52 | 27 |
    | `nboyer`, report's JVM | 2,206 (2,082-2,425) | 1,976 | 221 (5-6) | 31 | 15 | 57 | 28 |
    | `nboyer`, native | 1,115 (1,021-1,245) | 1,051 | 139 (1) |  |  | 2 | 14 |
    | `nboyer`, native, `-Xmx2g` | 1,032 (986-1,058) | 831 | 138 (1) |  |  | 2 | 14 |
    | `mperm`, JIT | 2,666 (2,553-2,740) | 1,931 | 241 (8) | 32 | 11 | 16 | 28 |
    | `mperm`, JIT, `-Xmx2g` | 2,094 (2,038-2,384) | 1,812 | 220 (8-9) | 30 | 10 | 53 | 28 |
    | `mperm`, report's JVM | 2,144 (2,094-2,398) | 1,608 | 256 (8-9) | 31 | 14 | 62 | 29 |
    | `mperm`, native | 1,374 (1,310-1,421) | 1,303 | 57 (1) |  |  | 22 | 14 |
    | `mperm`, native, `-Xmx2g` | 1,280 (1,207-1,361) | 1,202 | 59 (1) |  |  | 26 | 14 |
    | `paraffins`, JIT | 1,788 (1,751-1,822) | 1,222 | 295 (9) | 33 | 10 | 22 | 30 |
    | `paraffins`, JIT, `-Xmx2g` | 1,764 (1,723-1,814) | 1,198 | 275 (8-9) | 33 | 10 | 21 | 29 |
    | `paraffins`, report's JVM | 1,658 (1,572-1,693) | 1,082 | 271 (8-9) | 31 | 13 | 28 | 30 |
    | `paraffins`, native | 1,404 (1,190-1,462) | 1,200 | 62 (1) |  |  | 36 | 15 |
    | `paraffins`, native, `-Xmx2g` | 1,106 (1,060-1,170) | 1,091 | 62 (1) |  |  | 56 | 15 |

    *Classes* is the AOT cache's mapping (NMT's *Shared class space*, 25-29
    MB) and metaspace (2-4 MB) with the cache, and the JDK's CDS archive
    (12-14) and metaspace (15-16) without it (the report's JVM): the same 30
    MB either way. The native launcher's *Java heap* column is its isolate's
    heap and image heap, and its *libgraal* column its compilation isolate
    (`CompileInIsolates`, one for all its compiler threads), told apart by
    how much of the image heap each touched (7-8 MB and 9-11).

    What each part is, and whose:
    - *The young generation: the JVM's sizing, filled by our allocation.*
      With no `-Xms`, the initial heap is a 64th of the machine's memory, 2
      GB here with or without `-Xmx2g`, and the serial collector's young
      generation a third of it: 614 MB (eden 546, two survivor spaces of
      68). A program that allocates more than eden touches all of it before
      its first collection, and every program here did: `primes` and `fib`
      keep 6-7 MB alive after each collection and still have 557 MB of heap
      resident, 60-68% of their RSS. That is the machine's size, not the
      program's: on a 16 GB machine the same JVM would start a young
      generation of about 85 MB. How much a program allocates is ours, and
      the JIT allocates far more than the native launcher running the same
      code: `fib` 7.9 GB against 22 MB (`-XX:+PrintGCSummary`: no
      collection at all), `primes` 1.9 GB against 0.8, `nboyer` 18 GB
      against 9, `earley` 18 against 13 (the collections' before and after
      sizes, `-Xlog:gc`). JFR's allocation samples
      (`jdk.ObjectAllocationSample`, one run each, `-Xmx2g`) put 7.6 of
      `fib`'s 7.7 GB in `Object[]`, the calls' argument arrays, in every
      iteration, the compiled ones too (its collections come as often in
      the third as in the first), and `primes`' 1.8 GB in pairs (1.1 GB,
      the program's lists), `Object[]` (0.36) and `Long` (0.23). Why compiled code on HotSpot keeps the argument arrays that
      the native image's doesn't wasn't found here (M14-02 found it: the
      native image's calling convention, below).
    - *The old generation: the program's, and without a maximum the serial
      collector's growth.* At `-Xmx2g` the old generation holds what the
      program keeps alive and what earlier iterations promoted, and a full
      collection empties it when it fills (`earley` 2, `nboyer` and `mperm`
      1). Without a maximum (32 GB, a quarter of the memory) the collector
      grows the old generation instead of collecting it in full: `earley`
      made no full collection, held 3.6 GB after its last young collection
      (the garbage of its earlier iterations among it) and peaked at 4.5 GB
      against 2.3; `mperm` 2.7 against 2.1. `nboyer` and `paraffins` grew
      little (2.3 against 2.2, 1.8 either way). The native launcher's
      `Adaptive2` policy grows its heap the same way without a maximum
      (`earley` 3.4 GB against 1.5, `paraffins` 1.4 against 1.1).
    - *libgraal's isolates: GraalVM's defaults.* Each thread that compiles
      in libgraal gets an isolate of its own
      (`JVMCIThreadsPerNativeLibraryRuntime=1`): the host's JVMCI compiler
      threads (2-3 of the launcher's 4 host compiler threads; the rest are
      C1's) and Truffle's compiler threads, which on 16 cores are 6
      (`engine.CompilerThreads`' default, `min(cores / 4 + log2(log2(cores)), 16)`
      in Truffle's `BackgroundCompileQueue`). At the peak 8-9 isolates were
      alive in `primes`, `mperm` and `paraffins`, 6-8 in `fib`, about one
      per such thread (`earley` and `nboyer` peak later, when fewer threads
      compile: 2-9), each 25-40 MB: 7-8 MB of libgraal's image heap and the
      rest its heap. They are the second largest part, 150-300 MB where the
      peak comes while the program is still compiling, and nearly three
      quarters of the median program's RSS outside the Java heap (269 of
      371 MB). They are transient: Truffle's compiler threads end after 10
      s idle (`engine.CompilerIdleDelay`), the host's JVMCI threads after 1
      s (`JVMCICompilerIdleDelay`), and their isolates with them (`fib`'s RSS
      fell from 842 to 659 MB once its Truffle compiler threads ended, its
      isolates from 6 to 2). What
      each compiles is ours (the graphs' sizes); how many there are is
      GraalVM's.
    - *The rest: the JVM's.* Code cache 4-6 MB resident (9-17 committed),
      the collector's card table and other structures 3-12 MB (growing with
      the heap), malloc 15-70 MB, of which NMT accounts for 8-19 (arenas,
      symbols, the JVM's internals; the rest isn't attributed, and the
      larger figures come with the larger heaps), the
      JDK's and libgraal's libraries' text and data 25 MB, thread stacks
      2-3 MB: 50-110 MB in all. NMT itself cost 1-2 MB. The AOT cache is
      ours, and costs nothing: it replaces the CDS archive and most of the
      metaspace, and halves start-up ("The AOT cache").

    *Candidates for M14-02*, with what each would save, estimated from these
    numbers (the median program, `primes`, peaked at 928 MB here):
    1. *A smaller young generation*, the most: at 128 MB, about 430 MB of
       the median program's 928 (its heap 557 to about 130), and as much on
       every program that allocates more than 128 MB, at any heap size; but
       rejected below for `paraffins`' steady state (3.3-4.1 times), so it
       needs a size, or a policy, that `paraffins` doesn't pay for. These
       numbers bring no new evidence against that rejection; they show that
       the cost is the machine's memory, not the program.
    2. *Fewer libgraal isolates*, 100-200 MB on every program that compiles:
       `--engine.CompilerThreads=2` leaves 4 or 5 isolates of 8-9 (about
       130 MB at 30 MB each); `-XX:JVMCIThreadsPerNativeLibraryRuntime=2`
       to `4` shares an isolate among that many threads (3-5 isolates, about
       120-180 MB); `=0`, one isolate, saved most (RSS 0.70 times, rejected
       below for the first iteration's 1.41 times).
    3. *The JIT's allocation*: if `fib`'s calls allocated what the native
       launcher's do, it would touch tens of MB of eden instead of 546, and
       so would the other programs that the native launcher runs without a
       collection or nearly (`tak`, `takl`, `ntakl`, `fibfp`, `ack`, `sum`,
       `sumfp`, `fft`, ...: about 500 MB each). It doesn't move the median
       program (`primes` allocates 0.8 GB even natively), but it is ours,
       and fewer collections are faster too.
    4. *A bound on the heap's growth without a maximum*: `earley` 4.5 GB to
       about 2.3, `mperm` 2.7 to 2.1, nothing for the others. A default
       maximum heap is rejected below (it would fail a program that keeps
       more alive); the new evidence is that the growth comes from the
       serial collector's policy of growing rather than collecting in full,
       which a soft bound might change without failing anything.
    5. Not candidates: the AOT cache (above), the code cache, the
       collector's structures, the libraries and the stacks, under 60 MB
       together. On the native launcher, its compilation isolate (31-140
       MB) is the counterpart of item 2, and its heap's growth without a
       maximum of item 4.
  - *What M14-02 measured, and why none of it is the default.* Each
    candidate as a JVM option (or a launcher option) of the report's JVM
    (`-Xmx2g`, no AOT cache, the launcher's own options), on all 57 of
    ecraven's programs at the report's counts, 3 iterations in one process
    (`bench/postlude.scm`, as the report runs them), in a rotating order with
    an A/A pair (the default twice); built at `9953889` (#355, M13's exit),
    on the report's machine (Apple M3 Max, 16 cores, 128 GB) shared with
    other agents. Every run started at a 1-minute load of 10 or less and ran
    again if the load passed 10 while it ran (the load was 3.1 to 10.0).
    Geometric means over the programs of the ratio of the medians to the
    default's: the first iteration, the steady state (the best of the later
    two), the process's wall time and peak RSS; and the median over the
    programs of the median peak RSS, the report's measure (MB):

    | | Rounds | First iteration | Steady state | Whole process | Peak RSS | Median peak RSS |
    |---|--:|--:|--:|--:|--:|--:|
    | The default | 3 | 1 | 1 | 1 | 1 | 946 |
    | The default again (A/A) | 3 | 1.000 | 0.997 | 0.997 | 1.003 | 947 |
    | `-XX:JVMCIThreadsPerNativeLibraryRuntime=2` | 3 | 1.010 | 1.017 | 1.003 | 0.892 | 860 |
    | `-XX:JVMCIThreadsPerNativeLibraryRuntime=3` | 3 | 1.020 | 1.026 | 1.012 | 0.857 | 822 |
    | `-XX:JVMCIThreadsPerNativeLibraryRuntime=4` | 1 | 1.045 | 1.044 | 1.038 | 0.820 | 790 |
    | `--engine.CompilerThreads=3` | 1 | 1.024 | 1.037 | 1.028 | 0.878 | 841 |
    | `-Xmn256m` | 1 | 1.050 | 1.072 | 1.050 | 0.736 | 621 |

    (Three rounds for the defaults and the two closest candidates; the
    others were left after one, each slower in it than the closest were.)
    The rule for a launcher default is that the JIT's first iteration and
    steady state don't pay for it (the preamble: the JIT and the native
    image come first), and every candidate pays:
    1. *Fewer libgraal isolates* save what M14-01 estimated, 86 to 156 MB of
       the median program's peak, and cost compilation's throughput. With
       two threads to an isolate, the cost is small on average and
       consistent: the first iteration 1.011, 1.004 and 1.001 times in the
       three rounds (the A/A pair's 1.002, 0.994 and 0.993), the steady state
       1.015, 1.004 and 1.016 (1.000, 0.991, 0.997). It falls on the programs
       that compile the most: on 16 of them (`slatex`, `compiler`, `matrix`,
       `nucleic`, `dynamic`, `maze`, `chudnovsky`, `parsing`, `scheme`,
       `peval`, `conform`, `simplex`, `quicksort`, `sum1`, and `primes` and
       `ctak` for the memory; 2 more rounds), the first iteration 1.074 times
       (the A/A pair 1.016) and the steady state 1.032 (0.992): `slatex` 1.14
       to 1.23, `chudnovsky` 1.21, `parsing` 1.23 first. Neither giving
       the shared isolates more threads (`--engine.CompilerThreads=8` with
       it: 1.048 and 1.020 on those programs, peak RSS 0.919) nor a larger
       eden in each (`-Djdk.graal.internal.ExpectedEdenSize=32m` with it:
       1.056 and 1.057) won the time back. Fewer Truffle compiler threads
       (`--engine.CompilerThreads=3` of 6) save about as much and cost more; one
       fewer host compiler thread (`-XX:CICompilerCount=3`) saved 3% of the
       peak and cost 7% on those 16 programs (`sum1`'s steady state 2.5
       times). A hello-world program (`bazel-bin/scheme`'s `java` command
       with the AOT cache, 31 interleaved runs, the medians, load 8.9-9.2)
       starts in 127-128 ms and 135 MB with three or four threads to an isolate,
       against 130 ms and 168 MB: start-up would gain, but it isn't what
       the rule protects. So the launcher leaves libgraal's default (an
       isolate a thread), and `--vm.XX:JVMCIThreadsPerNativeLibraryRuntime=2`
       is a user's choice of about 90 MB for about 1-2% of the JIT's speed
       (docs/usage.md).
    2. *A smaller young generation* saves the most and is still rejected
       ("Rejected", below), with new evidence on the policies that might have
       spared `paraffins`. `-Xmn256m` takes the median program's peak from 946
       MB to 621, but `paraffins`' steady state is 3.84 times, `simplex`'s
       1.92, `ack`'s 1.36, `mperm`'s 1.24, and `paraffins` and `mperm` peak
       higher (2.0 GB against 1.5, 2.3 against 2.0: with `-Xmx2g`
       the old generation fills with what a young collection promoted
       before a full collection empties it). One run each of `paraffins`,
       `primes` and `mperm` (load 4.6-7.6): `-Xmn128m` makes `primes`' steady
       state 1.13 times (it peaks at 508 MB against 948), and promoting
       after one young collection (`-XX:MaxTenuringThreshold=0` or `1`) takes
       that back (0.084 and 0.081 s against 0.088), but not `paraffins`'
       (0.59-0.76 s against 0.24, at 128 or 256 MB) or `mperm`'s (0.65-0.76
       against 0.56). Starting the heap small so that the young generation
       grows with it at each full collection (`-Xms384m`, also with
       `-XX:MinHeapFreeRatio=70 -XX:MaxHeapFreeRatio=90`): `paraffins` 0.76
       and 1.56 s in its later iterations, `mperm` 0.82-1.19. The serial
       collector sizes its young generation only at a full collection, from
       the old generation's size, so no setting of it fits both kinds of
       program: one that allocates fast and keeps little (most of them, the
       median) wants a small one, and one whose data lives for an iteration
       (`paraffins`' radicals) a young generation that holds it. The other
       collectors resize theirs as they go, and are slower ("The collector",
       above).
    3. *The JIT's argument arrays* are HotSpot's, not ours. `fib`'s
       allocation (JFR's samples, `-Xmx2g`, 3 iterations: 7.48 GB, 7.39 of
       it `Object[]`) is the argument array of a call that Truffle doesn't
       inline: `fib`'s compilation inlines it into itself to a depth of 2
       and cuts the 8 calls below (`--compiler.TraceInlining`: 6 inlined, 8
       not), which call the compiled `fib` with its arguments. On HotSpot
       that call passes the array (`OptimizedCallTarget.callBoundary(Object[])`),
       so each allocates it: its final graph (`-Djdk.graal.PrintBackendCFG`)
       has 8 calls and 8 array allocations' slow paths. The native image's
       compilation of the same `fib`, with the same inlining, calls
       `SubstrateOptimizedCallTarget.compiledEntryReturnLong` with the
       arguments themselves (the procedure and a `long`), its array virtual
       and never allocated: SubstrateVM's own calling convention for
       compiled Truffle calls, which HotSpot's Truffle runtime doesn't have.
       So it allocates 23 MB in all and never collects
       (`--vm.XX:+PrintGCSummary`), and runs in 0.35 s against the JIT's
       0.61. Nothing in the language makes the difference; a call that
       Truffle inlines allocates nothing on either.
    4. *A bound on the heap's growth without a maximum* has no mechanism in
       the serial collector. A young collection promotes into the old
       generation as long as its free space and what it hasn't committed yet
       hold what it expects to promote, so it grows it rather than collecting
       it in full, up to the maximum. `-XX:SoftMaxHeapSize=2g` (which only
       some collectors read) and `-XX:MinHeapFreeRatio=10
       -XX:MaxHeapFreeRatio=20` (the sizing after a full collection) change
       nothing: `earley` peaks at 4.56
       and 4.64 GB against 4.59 with no `-Xmx`, `mperm` at 2.67 and 2.65
       against 2.66, where `-Xmx2g` gives 2.43 and 2.00 (one run each, load
       8.9-9.5). G1 with the same soft maximum peaked at 9.2 GB on
       `earley`. So the bound left is a default maximum heap, rejected below:
       a user whose program grows sets `--vm.Xmx` (docs/usage.md).
    5. *The collector for large heaps (M12-04)*: neither launcher chooses
       one itself. Which is faster depends on how much the program keeps
       alive, which the launcher can't know before it runs: G1 makes
       `nboyer` faster on the JVM and most programs slower (M8-05, M11-10,
       "The collector", above), and `BySpaceAndTime` makes the native
       launcher's large heaps faster and smaller but costs a program that
       allocates moderately 130 to 300 MB ("The native image's collector",
       below). Each stays an option docs/usage.md names.
    6. *The native launcher* has one compilation isolate for all its
       compiler threads (`CompileInIsolates`), so item 1's counterpart is
       fewer Truffle compiler threads, which it was measured with, the
       report's way (its `--vm.Xmx2g --vm.XX:+PrintGC`), interleaved with
       an A/A pair, 3 rounds, load 2.9-9.8: `--engine.CompilerThreads=3`
       (of 6) takes its median peak RSS from 191 MB to 184 (the A/A pair
       195), its peak RSS 0.865 times on the geometric mean, and makes its
       first iteration 1.014 times and steady state 1.026 (the A/A pair
       0.991 and 0.996; `nucleic` 1.47, `simplex` 1.27, `matrix` 1.23
       first), in each round. Rejected too. Item 2's counterpart,
       `BySpaceAndTime`, and item 4's, its heap's growth without a
       maximum, were measured at M12-04 and M13 ("The native image's
       collector" and "Not changed: the collector", below).

    So the report's median peak RSS stays where M13's exit left it: 948 MB
    for the JIT and 195 for the native launcher before (`docs/benchmarks.md`
    at #355), 952 and 194 after (`bench-report --implementations jit,native
    --scale 0.1`, its memory table, on the same machine at a load of 3.1 to
    7.3, the launchers unchanged).
  - *Compiler threads.* `-XX:CICompilerCount=4` where the JVM would start
    more (16 processors or more; it starts 3 with 4 to 7, and 4 with 8 to
    15): fewer libgraal isolates, and fewer host compilations competing with
    the program and the Truffle compiler for the cores as it starts.
    On 24 of ecraven's programs at the report's counts (0.1 times their
    own, `-Xmx2g`, 3 iterations in a fresh JVM; 2-3 interleaved rounds, the
    medians; an Apple M3 Max shared with other agents), against the JVM's
    12: the first iteration 0.96 times (geometric mean), the steady state
    1.00, the whole process 0.93, and peak RSS 0.92 (the median 1050 MB
    against 1108). Two programs moved in every round, with 2 and 3 threads
    too: `mperm`'s steady state 0.60 times, `paraffins`' 1.30. With 2
    threads: 1.03, 1.01, 0.97 and 0.90; with 3: 1.00, 1.02, 0.95 and 0.89.
    A hello-world program took 321 ms and 233 MB against 398 ms and 342 MB
    (31 interleaved runs, the medians).
  - *The VM's output.* HotSpot's own console output (`tty`: what
    `-XX:+PrintFlagsFinal`, `-XX:+PrintCompilation` and the like print, a
    thread dump on SIGQUIT, and libgraal's messages, which the compiler's
    isolates write through the `_log` hook HotSpot gives them) goes to
    standard output by default, into the program's output. The JVM launcher
    starts its JVM with `-XX:+DisplayVMOutputToStderr`, so it goes to
    standard error, where the native launcher writes its VM's
    (`--vm.XX:+PrintFlagsFinal`); and with it off, `-XX:-DisplayVMOutput`
    (a diagnostic flag, unlocked for it alone:
    `-XX:+UnlockDiagnosticVMOptions -XX:-DisplayVMOutput
    -XX:-UnlockDiagnosticVMOptions`), unless the options ask for more than
    the heap's and the stacks' sizes (`-Xmx`, `-Xms`, `-Xmn`, `-Xss`) and
    system properties: any other JVM option, and any of the compiler's
    (system properties that start with `jdk.graal.`, `graal.`, `jvmci.`,
    `libgraal.`, `jdk.libgraal.`, `polyglot.engine.` or
    `polyglot.compiler.`, and the launcher's `--engine.` and `--compiler.`
    options: with `--compiler.InstrumentBoundaries`, Graal prints the
    profile there), leaves it on, so that an option never loses what it
    prints (M10-04's rule). The stream is left to the JVM options that choose one
    (`-XX:±DisplayVMOutputToStdout`, `-XX:±DisplayVMOutputToStderr`), and
    each of those is an option that asks. Off, because libgraal prints a
    Java stack trace there when the heap fills during a compilation
    (docs/upstream.md, "A full heap during a libgraal compilation"; D8,
    "Running out of memory"), and nothing else reaches it:
    `jdk.graal.LogFile` doesn't (it is the isolate's `System.err`, not
    Graal's `TTY`), nor `engine.CompilationFailureAction` (the failure's
    own handling fails), nor a log handler (it isn't Truffle's logging).
    What off costs: a thread dump on SIGQUIT (`kill -3`, `Ctrl-\`) prints
    nothing; `jcmd <pid> Thread.print` still prints one, and so does
    SIGQUIT with any option that asks (`--vm.XX:+DisplayVMOutputToStderr`).
    The JVM's errors as it starts (*"Invalid maximum heap size"*) and a
    crash's report aren't `tty`'s, and print as before, as do unified
    logging (`-Xlog`, `-XX:+PrintGC`, on standard output unless it says
    otherwise) and the JVM's warnings. The JVM still takes the AOT cache
    with these flags. The native launcher has no `tty` and no libgraal:
    unchanged. Rejected: only moving the output to standard error (the
    stack trace stays, on standard error, which D8 promises a full heap's
    report keeps free of Java stack traces); turning it off whatever the
    options (`--vm.XX:+PrintFlagsFinal` would print nothing); and sending
    it to a file (`-XX:+LogVMOutput -XX:LogFile=`: a file of XML per run,
    somewhere).
  - **The primitives' registry.** An area's primitives are the constants of
    an enum in its builtins file (`NumberPrimitives.Primitive`, ...): each
    has the primitive's name, its arity and what its calls give
    (`PrimitiveSpec.Result`), and is the factory of its node, which a
    `switch` on the constant makes. A primitive's `PrimitiveRootNode` makes
    its node on the primitive's first call, not when the context makes the
    root. Each name is written once, and `PrimitiveRegistryTest` checks every
    primitive against the registry as it was before (`primitives.txt`).
    - *Why.* The areas' lists had a lambda or a constructor reference per
      primitive as its factory, 310 for 283 primitives, and the first context
      linked every one, a hidden class each, and then made every node. Without
      the AOT cache, `Builtins.primitives()`'s first call in a fresh JVM took
      56-62 ms and allocated 12.2 MB; it takes 5 ms and 1.3 MB. A hello-world
      program (`bazel-bin/scheme`'s `java` command, 21 interleaved runs, the
      medians, load 4-5) took 325 ms against 352 (the fastest runs 306
      against 338), allocated 54 MB against 65 (`-XX:-UseTLAB`), and peaked
      at 230 MB against 244. With the AOT cache, which had them linked, it
      is the same: 141 ms against 143, 8.6 MB allocated against 8.8. The
      native launcher pre-initializes its context: 9.7 ms either way (31
      runs), its executable 80 KB smaller.
    - *A `return` in each case.* The `switch` is a statement in a method
      typed `Object`, not a switch expression: javac joins a switch
      expression's cases as their common class `PrimitiveNode`, and the
      JVM's verifier then loads every node class (151) to check that each
      case's is one, as it verifies the enum. That took 14 ms and 4.1 MB of
      `primitives()`'s first call. Returned as `Object`, a node class is
      loaded only when a node of it is made. The cost: javac doesn't check
      that the cases cover the constants, so the test makes every node.
    - *Rejected:* a `switch` on the name beside the list (each name twice);
      method handles made on a primitive's first call (reflection, which the
      native image restricts: D10); a table generated at build time (the
      Truffle DSL processor makes none, and a processor of our own is more
      machinery than an enum).
  - **The AOT cache.** JDK 25's AOT cache (JEPs 483, 514 and 515, the successor
    of AppCDS): the classes a training run loaded, parsed, verified and
    linked, the module graph, and their profiles, mapped from a file as the
    JVM starts. `scheme_runtime` (`bazel/java_module.bzl`) trains it with a
    small program (`bazel/aot-training.scm`) as a build action, for
    `bazel-bin/scheme`'s module path, and writes beside it a stamp: the
    size, modification time and real path of the JDK's modules image and
    of each jar. The JVM checks those itself and compares the run's module
    path with the real paths it was trained with, so the action passes it
    real paths and the launcher passes them too.
    A hello-world program (31 interleaved runs of the `java` command
    `bazel-bin/scheme` runs, the medians, load 5-15) took 175 ms and 273 MB
    against 398 ms and 342 MB without it, and 133 ms and 169 MB with the
    4 compiler threads too. On the 24 programs above (2 rounds, a cache
    trained the same way by hand): the first iteration 0.95 times, the
    steady state 1.00, the whole process 0.85, RSS 0.99. The cache is
    34 MB and its action takes about 2 s.
    - *Where it is valid.* The cache names the files' real paths, so it is
      valid only where it was made: the action runs here for this machine's
      `bazel-bin/scheme` and neither reads nor writes the remote cache
      (`no-remote`); for a Linux target (the tests, CI) it runs on the
      executors, where the launcher finds it stale. A cache the JVM can't
      use leaves it with no class sharing at all, the JDK's own archive
      included, which starts slower than no cache (a hello-world program
      880 ms against 400), so the launcher compares the stamp with the
      files first (17 `stat`s) and leaves the cache out when they differ
      (Bazel downloaded a jar again, say), as well as when the JVM options
      choose class sharing themselves (`-Xshare`, `-XX:SharedArchiveFile`,
      `-XX:AOTCache`, ...). Bazel's actions are keyed on contents, not
      modification times, so Bazel can make an input again, the same
      bytes at a new time, while the cache's action stays up to date: it
      did with `bazel/jdk/` (#239, M11-02), which came from the remote
      cache at the time of each download, after a Linux build had
      replaced it (D11, "An output directory per platform": before M12-09) or a
      switch between `--config=local` and the remote config. So for a
      non-Linux target the JDK is copied here too (`no-remote`), keeping
      the release's times however often it is copied. The JVM itself
      checks the modules image's size, not its time (a cache with a stale
      stamp for it alone was taken, with `-XX:AOTMode=on`); the jars'
      times it checks, but their actions are the same for either platform,
      so a Linux build leaves them as they are (it did).
    - *Which JVM options it takes.* The JVM checks a cache against far
      more than class sharing (JDK 25's `FileMapHeader::validate`,
      `FileMapInfo::validate_aot_class_linking`,
      `AOTClassLocationConfig::validate`, `Modules::ArchivedProperty`,
      `CDSConfig::has_unsupported_runtime_module_options`): the object
      layout (`-XX:+UseCompactObjectHeaders`, `-XX:ObjectAlignmentInBytes`,
      `-XX:-CompactStrings`), compressed pointers (`-XX:-UseCompressedOops`,
      and so a heap over 32 GB: `-Xmx40g`, or `-XX:MaxRAMPercentage=50` on
      a 128 GB machine), the collector (ZGC uses none),
      verification (`-Xverify:all`), the profiles' settings when it has
      profiles (`-XX:TypeProfileLevel`, which `-Xint` and
      `-XX:-UseJVMCICompiler` change), the module options (`--add-opens`,
      `--add-exports`, `--add-modules`, so `-XX:StartFlightRecording`'s
      `jdk.jfr` too; `--limit-modules`, `--patch-module`), a longer boot
      class path, `java.system.class.loader`, `java.security.manager`, a
      JDWP agent and any agent with a class-file hook. Some depend on
      values and on the machine, and each JDK adds some, so no list the
      launcher kept would be right. So it asks the JVM: it passes the cache
      with `-XX:AOTMode=on` (JEP 483: the JVM must use the cache, or it
      stops as it starts with *"Unable to use AOT cache."* and the reason),
      and given JVM options of the user's (the command's, `--vm.`,
      `JDK_JAVA_OPTIONS`, `JAVA_TOOL_OPTIONS`) or of its own beyond the
      cache's (#219's `-XX:-UseJVMCINativeLibrary`), it first runs the same
      `java` command with `--dry-run` (the JVM starts and loads the main
      class, and runs nothing), its output dropped, and leaves the cache out
      if that fails. Before, with `-XX:AOTMode=auto` (the default) and its
      `aot` and `cds` logging off, the JVM refused the cache silently and
      started with no class sharing at all (`MetaspaceShared::
      initialize_runtime_shared_and_meta_spaces` turns `UseSharedSpaces`
      off; it doesn't fall back to the JDK's archive). Options that the
      JVM doesn't check the cache against need no asking: system properties
      other than the JDK's, `-Xss` and `-Xlog:`; nor do the serial, parallel
      and G1 collectors, which `//tests:launcher_vm` checks it takes. The
      `--dry-run` adds about 45 ms where the JVM takes the cache and 25 where
      it refuses it. A hello-world program (the launcher's choice and its
      `java` command, the old harness against the new, 19-23 interleaved
      rounds, the medians, an Apple M3 Max at a load of 5.5-10, rounds above
      10 left out): with no options 132 ms either way, with `-Dx=y` or G1
      133-134; with `-Xmx1g` 178 against 132 (the check); with compact
      headers 360 against 336 and with `-XX:-UseCompressedOops` 358 against
      339 (the check: the JDK has no archive for either, so neither shares
      any class); with `--add-opens` in `JDK_JAVA_OPTIONS` 319 against 341
      (the JDK's archive, which the refused cache had turned off); with no
      cache (`-Xshare:auto`) 289. Leaving the cache out prints nothing: the
      user's option takes effect, and what gives way is the launcher's own
      default, as the serial collector does to `--vm.XX:+UseG1GC`; a note
      would be on the program's stderr on every run (docs/usage.md says
      it). With `-XX:AOTMode=on` and the logging on, a cache the JVM refuses
      after all (one of those collectors, say) is an error that says why.
      *Rejected:* a list of the options the cache records (above);
      `-XX:AOTMode=auto` with the JVM's warning (the run starts with no
      class sharing, where the JDK's archive is often still usable); and
      retrying when the JVM refuses it: the launcher `exec`s the JVM, whose
      stderr is the program's.
    - *Why not on the tests' runtime.* `//:launcher_runtime`, which the
      tests and `bazel run //:r7rs` (the benchmarks) run, has none: every
      test would wait for the action, and none could use it on the
      executors. So the benchmarks' and `bench-check`'s start-up don't
      include it.
    - *Rejected:* a dynamic archive (`-XX:ArchiveClassesAtExit`, JDK 13's
      AppCDS for an application's classes on top of the JDK's archive):
      a hello-world program took about 300 ms against the AOT cache's 190
      (single runs; 15 interleaved on a loaded machine: 384 against 193
      and 716 without), since it shares classes but neither links them nor
      keeps the module graph. Creating the cache as the launcher first
      runs (`-XX:AOTCacheOutput`, or `-XX:+AutoCreateSharedArchive`): the
      first run pays 1.5-4 s, and the launcher would write into the user's
      files.
  - *Rejected.* A smaller young generation (`-XX:NewSize=64m` or `128m`,
    `-Xms64m`, `256m`, `512m`), on 13 allocation-heavy programs (`-Xmx2g`,
    2 rounds): peak RSS 0.70-0.75 times (0.63 on all 24 with `-Xms64m`), but
    the steady state 1.07-1.09 times: `paraffins` 3.3-4.1 times (its
    radicals, hundreds of MB that live for an iteration, are copied and
    promoted instead of dying in a young generation that holds them),
    `earley` 1.2, `gcbench` 1.1. The serial collector sizes its young
    generation only at a full collection, so a small one stays small.
    (Re-measured on all 57 programs, with other tenuring and sizing
    policies, at M14-02: above.) A default maximum heap: the JVM's (a quarter of the memory) only
    bounds the heap, and what a program touches is the young generation;
    a lower one would fail programs that keep a lot alive (`earley`, 1.1
    GB). `-XX:TieredStopAtLevel=1` (no host compilation by libgraal):
    a hello-world program starts in 300 ms and 167 MB, but the host's
    Java runs C1's code: the steady state 1.45 times (`equal` 8.6, `browse`
    5.5, `fib` 2.6). One libgraal isolate for every compiler thread
    (`-XX:JVMCIThreadsPerNativeLibraryRuntime=0`): RSS 0.70 times, but the
    first iteration 1.41 times and the steady state 1.10 (`compiler` 2.2,
    `parsing` 3.2 first): the compilations wait for each other. A smaller
    libgraal eden (`-Djdk.graal.internal.ExpectedEdenSize=4m`, `8m`): no
    change in RSS, the first iteration up to 6% slower.
    `-XX:ReservedCodeCacheSize`: the code cache's size is reserved address
    space; what it uses (16 MB for a hello-world program) is what it
    compiled.
- **VM options.** Both launchers take the host VM's options as
  `--vm.<option>` among their options (before the program file; after it,
  they are the program's arguments), as GraalVM's language launchers do,
  and with GraalVM's mechanisms. The framework (`AbstractLanguageLauncher`)
  applies none of them in a JVM, which has already started: in GraalVM, the
  launcher that starts the JVM does (its launcher scripts, and the native
  thin launchers' C part, which starts the JVM with them and restarts it if
  the Java side finds it guessed them wrong). In a native image, the thin
  launcher's C part has created the isolate with them, and it sets none; in
  a native executable without one, it sets them in the process
  (`RuntimeOptions`).
  - *The JVM launcher.* `bazel-bin/scheme` is that script
    (`tests/harness/scheme.py`, behind the checks of `bazel/launcher.bzl`,
    D11): `Runtime.launcher` takes each `--vm.` option
    before the program file out (`split_vm_options`, which parses as
    `SchemeMain.preprocessArguments` does) and starts the JVM with it as
    `-<option>` (`--vm.cp=` and `--vm.classpath=` as `-cp`, `--vm.p=` and
    `--vm.-module-path=` appended to the launcher's module path, as
    GraalVM's thin launcher appends them in its JVM mode (D20, "The
    launchers"; the AOT cache is then left out, being for the launcher's
    module path alone), `--vm.@<file>` as `@<file>`: "Options", argument
    files), as GraalVM's
    launcher scripts do (the framework expects them to have taken the
    options out: `Launcher.parsePolyglotOption`). They are JVM options like the command's, so
    the launcher's own (the collector, the compiler threads, the AOT cache)
    give way to them the same way. One that reaches `SchemeMain` in a JVM
    wasn't applied (the launcher started with `java`), and is an error that
    names the JVM option to give `java` instead; before, the framework ignored
    it, so `--vm.XX:+UseG1GC` and even `--vm.Xmx2m` ran as without them.
  - *The native launcher (M10-01).* `bazel-bin/scheme-native` is GraalVM's
    thin launcher, whose C part creates the isolate of the library beside it
    with the `--vm.` options as its VM options, the way GraalVM's language
    standalones start (the decision and how it works: below). So every
    option, the heap's sizes and the collection policy among them, takes
    effect as the isolate starts, and every argument after the program file
    is the program's. `SchemeMain` hands each `--vm.` option back to the
    framework, which checks it found the ones the C part took and sets none
    itself; a `--vm.` argument after the file makes the C part run the
    process again without it. `--vm.Xss` is also the evaluation thread's
    stack ("The evaluation thread"). A class path (`--vm.cp=`) is an error
    from the launcher; a collector (`--vm.XX:+UseG1GC`) is one from the
    isolate's creation, as any option it doesn't know ("The native image's
    collector": it is chosen when the image is built). The executable takes
    no VM option in `java`'s form: `-Xmx2g` before the file is an error that
    names `--vm.Xmx2g`.
  - *Before M10-01 (#203, #206).* The executable was the image itself, and
    two things went wrong with it:
    - *Startup-only options.* The framework's `RuntimeOptions.set` can't set
      the heap's sizes once the process has started (`--vm.Xmx512m` failed
      as "does not specify a valid number", `--vm.XX:MinHeapSize=1g` as
      *immutable*: `RuntimeOptionKey.validateValueBeforeUpdate`, *"is
      immutable and can only be set during startup"*, for the
      `RegisterForIsolateArgumentParser` options), and nothing tells which
      options can. So #203 had `SchemeMain` run the executable again
      (`ProcessProperties.exec`) with its `--vm.X...` and `--vm.XX:...`
      options as its own `-X...` and `-XX:...` options, which native-image
      took as the process started: a second start, about 5 ms, whenever
      such an option was given.
    - *A program's arguments in the VM's forms.* SubstrateVM reads `-X...`,
      `-XX:...` and `-D...` from the whole command line as it creates an
      executable's isolate, before `main` runs (25.5's
      `IsolateArgumentParser.parse`, then
      `RuntimeOptionParser.parseAndConsumeJavaMainOptions`), and `main` gets
      what is left. So `scheme-native prog.scm a -Xmx3g -Dx=y b` ran
      `prog.scm` with `(command-line)` = `("prog.scm" "a" "b")`, a 3 GB
      maximum heap and the property `x`; one it didn't know (`-XX:+Foo`)
      or couldn't read (`-Xmxfoo`) stopped it before the launcher ran
      (`Error: Could not find option 'Foo'`, status 1), and `-Xss1k` made
      it overflow its stack. The executable's `-H:-ParseRuntimeOptions`
      (*"Parse and consume standard options and system properties from the
      command line arguments when the VM is created. Default: + (enabled)"*,
      `native-image --expert-options-all`), which GraalVM builds its own
      launcher executables with (`sdk/mx.sdk/mx_sdk_vm_impl.py`: `if
      isinstance(image_config, mx_sdk.LauncherConfig): build_args +=
      ['-H:-ParseRuntimeOptions']`), gave the program all six, but turned
      off every source of startup options: #203's restart then failed
      (`--vm.Xmx64m` → `Unrecognized argument: '-Xmx64m'`), and SubstrateVM
      reads options from nothing else at startup (no environment variable).
      The executable would have lost `-Xmx` (the comparative report's
      `-Xmx2g`), `-Xms1g` and the collection policies, worth more to its
      users than arguments of those forms are to programs (#206). GraalVM's
      standalones have both through a thin launcher, which M10-01 took.
  - **Decision (M10-01): the native launcher is GraalVM's thin launcher in
    front of the image as a shared library**, as GraalVM's language
    standalones ship (the maintainer's choice of #206's follow-up (b)). It
    replaces the restart above (#203). Sources are 25.5's, at the tag
    `graal-25.5.5.0.3` that the GraalVM CE release names.
    - *The executable* (`bazel-bin/scheme-native`) is
      `sdk/src/org.graalvm.launcher.native/src/launcher.cc`, unmodified,
      fetched at that tag with a pinned sha256 (`@graalvm_launcher_cc`,
      `bazel/graalvm.bzl`, beside the GraalVM it belongs to) and compiled
      as a `cc_binary` (`//:scheme-native`), with the defines
      `NativeLibraryLauncherProject.cflags` gives it
      (`sdk/mx.sdk/mx_sdk_vm_impl.py`): `LAUNCHER_CLASS`
      (`scheme.launcher.SchemeMain`), `LAUNCHER_MAIN_MODULE`,
      `LIBLANG_RELPATH` (the library, beside it), `GRAALVM_VERSION`,
      `DIR_SEP`, `CP_SEP`, and `LIBJVM_RELPATH` and, on macOS, `LIBJLI_RELPATH`,
      which only its JVM mode uses (there is no JVM here: it is the mode it
      falls back to when the library is missing, so they name the library
      too, and its error names the missing file); with `-ObjC++` and
      Foundation on macOS, and the C++ library linked statically on Linux,
      as GraalVM links it (`-static-libstdc++`; GraalVM's own build uses
      LLVM's libc++). Without `LAUNCHER_MODULE_PATH`, `LANGUAGES_DIR` and the
      other JVM-mode defines.
    - *What it does* (`launcher.cc`, `main` and `jvm_main_thread`): it
      takes every `--vm.<option>` on the command line as the VM option
      `-<option>` (`--vm.cp=` and the other path options it keeps for JVM
      mode), loads the library from `LIBLANG_RELPATH` relative to its own
      real path, and creates the isolate with `JNI_CreateJavaVM` and those
      options, on a thread of its own (on macOS always, where the first
      thread runs the Cocoa event loop; elsewhere when `--vm.Xss` exceeds
      the main thread's stack). Then it calls the framework's JNI entry
      point, `AbstractLanguageLauncher.runLauncher(byte[][], byte[][], int,
      long, boolean)` (`launcher-common`, whose `jni-config.json` registers
      it and `RelaunchException.vmArgs`), with the arguments. The framework
      creates the launcher from the build-time property
      `org.graalvm.launcher.class`, and after `preprocessArguments` checks
      (`validateVmArguments`) that the `--vm.` arguments the launcher
      returned are the ones the C part took. If not (a `--vm.` argument
      after the program file is the program's), it throws
      `RelaunchException` with the right ones, and the C part puts them in
      `GRAALVM_LANGUAGE_LAUNCHER_VMARGS` and `_<n>` and `execve`s itself,
      which then takes those instead of the command line's. In the
      process, the framework sets none of them (`maybeExec` with the thin
      launcher): the isolate was created with them.
    - *The library* (`libschemevm`, `lib<language>vm` as GraalVM names it) is
      built as `mx_sdk_vm_impl.py` builds a `LanguageLibraryConfig` with
      launchers (`NativeImageProperties.contents`): `--shared`,
      `-Dorg.graalvm.launcher.class=<the launcher>`, `-H:-InitializeVM` (the
      framework's `maybeExec` runs the startup hooks, `VMRuntime.initialize`,
      once the options are processed), and `-R:+EnableSignalHandling`,
      `-R:+InstallSegfaultHandler` and `-H:+InstallExitHandlers`, which an
      executable has by default and a shared library doesn't. The language
      macro (`--macro:truffle-language-library-community`, which adds polyglot
      isolates' guest feature) and the monitoring features aren't taken:
      neither is in what the executable has today. `//:scheme-native`'s
      options stay (the pre-initialized context, native access for JLine,
      `-march=compatibility`, `--//:native_gc`, `--//:native_graalvm`).
    - *Without `-H:-ParseRuntimeOptions`*, unlike GraalVM's executables: mx
      adds it for a `LauncherConfig` only, and adds `-H:-InitializeVM` to a
      `LanguageLibraryConfig` instead (`mx_sdk_vm_impl.py`, the
      `is_sdk_launcher` branch). The switch gates every source of runtime
      options, `JNI_CreateJavaVM`'s included (`IsolateArgumentParser.shouldParseArguments`
      → `GuestStagingDependencyBridgeImpl.shouldParseRuntimeOptions`):
      a library built with it ignored the thin launcher's options
      (`--vm.Xmx64m` let a program keep 200 MB alive, and `--vm.XX:+VerboseGC`
      printed nothing), while built without it, `--vm.Xmx64m` ended that
      program with *"Garbage-collected heap size exceeded"*, and `--vm.Xms1g
      --vm.XX:InitialCollectionPolicy=BySpaceAndTime` gave *"GC policy: by
      space and time"*, *"Minimum heap size: 1024M"*. It isn't needed
      either: an isolate that `JNI_CreateJavaVM` creates parses only the
      `JavaVMOption`s it is given (`JNIInvocationInterface.JNICreateJavaVMPrologue`,
      with no program name), never the process's command line. So
      `scheme-native prog.scm a -Xmx3g -XX:+Foo -Dx=y b` gives the program
      all six arguments (`//tests:launcher_vm_native`).
    - *The executable's own options are `--vm.` ones only*, as for GraalVM's
      launchers: a `-X...`, `-XX:...` or `-D...` before the program file is
      an error that names the `--vm.` form (`-Xmx2g`: use `--vm.Xmx2g`).
      `bench.py`'s native options and docs/usage.md's commands take that form.
    - *Costs.* A second file: the executable finds the library beside its
      real path, so the two go together. A `--vm.` argument after the
      program file costs a second start (the relaunch). A collector option
      (`--vm.XX:+UseG1GC`) reaches `JNI_CreateJavaVM`, which rejects it as
      any option it doesn't know (*"Could not find option 'UseG1GC'"*, then
      the launcher's *"JNI_CreateJavaVM() failed."*, status 255) before the
      launcher's Java code runs, so the launcher's own message for it (#203)
      can't be shown without changing `launcher.cc`; docs/usage.md says the
      collector is chosen when the executable is built. `--vm.cp=` still
      reaches the launcher, and its error stays.
    - *Building it.* The executable is a `cc_binary` on Bazel's C++
      toolchains, and the library a `native_library` (`bazel/java_module.bzl`)
      that declares the C++ toolchain type, so both build on the execution
      platform of the target's toolchain: GCC on the executors for a Linux
      target, Xcode's clang on this Mac for a macOS one (D11, "Platforms and
      C and C++ toolchains"). The launcher's flags follow GraalVM's per
      platform (`select()`); on Linux, `-include memory`, since `launcher.cc`
      uses `std::unique_ptr` without including `<memory>`, which LLVM's
      libc++ includes for it and GCC's libstdc++ doesn't. The JDK's JNI
      headers are a `cc_library` (`@graalvm//:jni`). The executable and the
      library are both in the package's output directory, so
      `bazel-bin/scheme-native` finds `bazel-bin/libschemevm.*` beside its
      real path, and the library is in its runfiles for the tests.
    - *Measured.* The executable before (`main` after #210) and after, on an
      Apple M3 Max shared with other agents (load 9 to 12), wall time and
      peak RSS. Startup, medians of 21 interleaved runs (two rounds for the
      first two rows):

      | | Before | After |
      |---|---:|---:|
      | `scheme --version` | 9.6, 9.8 ms; 15.0 MB | 10.1, 9.9 ms; 15.6 MB |
      | A hello-world program | 10.1, 11.1 ms; 20.3 MB | 10.4, 10.8 ms; 20.8 MB |
      | The REPL, at end of input | 9.9 ms; 19.3 MB | 10.2 ms; 19.8 MB |
      | `--vm.Xmx512m` and a hello-world program | 15.5 ms (#203's restart) | 10.6 ms |
      | A hello-world program with a `--vm.` argument (a relaunch) | | 17.8 ms |

      ecraven's programs as the comparative report's native column runs them
      (`bench-report --implementations native`, `--vm.Xmx2g`, 3 iterations
      in one process; medians of interleaved rounds, 2 for the first three,
      5 for `divrec` and `primes`, where one round of the 5 ran 1.6 and 3
      times slower with more collections, and the others overlap): the
      first iteration, the steady state, peak RSS:

      | | Before | After |
      |---|---:|---:|
      | `fib` | 1.82 s, 1.81 s; 72 to 106 MB | 1.82 s, 1.82 s; 72 to 76 MB |
      | `nboyer` | 6.3 s, 4.8 s; 1.05 GB | 6.0 s, 4.7 s; 1.03 GB |
      | `earley` | 9.2 s, 9.6 s; 1.55 GB | 9.2 s, 9.8 s; 1.53 GB |
      | `divrec` | 3.35 s, 3.29 s; 164 MB | 3.47 s, 3.35 s; 163 MB |
      | `primes` | 0.82 s, 0.76 s; 187 MB | 0.81 s, 0.76 s; 185 MB |
      | `tests/space/deep-recursion-1m.scm` (7 runs) | 629 ms; 387 MB | 637 ms; 380 MB |
      | `tests/space/deep-apply-1m.scm` (7 runs) | 967 ms; 486 MB | 978 ms; 453 MB |

      The executable was 55.34 MB; the thin launcher is 0.10 MB and the
      library 55.36 MB.
    - *Rejected.* Building the executable with `-H:-ParseRuntimeOptions`
      alone (#206's (a)): it loses the startup-only options (above). Launcher
      logic of our own (#203's restart, or parsing in C): GraalVM's mechanism
      does the job, and is what its standalones are tested with. Compiling
      the launcher with the host's `c++` in an action of its own, with
      `no-remote-exec` for a macOS target (the first version of #211): D11's
      "Platforms and C and C++ toolchains" has why.
  - `//tests:launcher_vm` checks the JVM launcher's, and the local
    `//tests:launcher_vm_native` the native launcher's (the heap's sizes
    and the collection policy from `-XX:+VerboseGC`, a maximum that a
    program exceeds, also after a relaunch, a program's arguments in the
    VM's forms and as `--vm.` ones, the errors).
- **Options (M10-04).** Every option either takes effect or stops the
  launcher with an error that says why: the maintainer's rule, no option is
  ignored. Each class follows GraalVM's launcher conventions (Truffle's
  [Options.md, "Default Language Launcher Options"](https://github.com/oracle/graal/blob/master/truffle/docs/Options.md#default-language-launcher-options);
  [Polyglot Programming](https://www.graalvm.org/latest/reference-manual/polyglot-programming/):
  *"The format is: --<languageID>.<property>=<value>"*), and the framework
  (`launcher-common` 25.5's `Launcher.parsePolyglotOption`) does the
  checking: an option it doesn't know is *"Unrecognized argument"*, status 2
  (`abortUnrecognizedArgument`), a bad value or an experimental option without
  `--experimental-options` status 1 (`abort`). The launcher's own errors about
  those options take the same statuses (they were 64 for `--vm.` ones, #203);
  only its own options (`-I`, `--stack-size`, `--end-status`) keep EX_USAGE.
  docs/usage.md, "Options", has the table, per launcher; what #205, #211 and
  the audit found ignored, and what the launcher does now:
  - *A VM-wide engine option* (`--engine.TraceTransferToInterpreter`): on
    HotSpot the process's first engine fixes it (`HotSpotTruffleRuntime.StaticOptions`;
    a later engine's value gets *"it was previously initialized with
    'false'. The option has therefore no effect"*). That first engine is the
    framework's own, which it creates without the command line's options to
    look their descriptors up (`LanguageLauncherBase.getTempEngine`,
    `useSystemProperties(false)`), so the option never took effect. The
    runtime also reads the system property as that engine is created, so
    `SchemeMain.preprocessArguments`, which runs before it, sets
    `polyglot.engine.TraceTransferToInterpreter=true` (what the warning
    recommends), and clears it once the framework's engine exists, so that
    the warm-up's engine, which allows no experimental options, still
    starts. `engine.Profiling` is the process's too, the last engine's: the
    warm-up's would set it back, so the launcher doesn't warm up with it.
    `engine.TraceDeoptimizeFrame` (#213) is the engine's own (`EngineData`):
    it prints when something reads a compiled frame with
    `FrameInstance#getFrame(READ_WRITE|MATERIALIZE)`
    (`OptimizedFrameInstance.getFrameFrom`), which the runtime never does (it
    walks no Truffle frames), so it has nothing to print.
  - *The compiler's instrumentation* (`--compiler.InstrumentBoundaries`,
    `--compiler.InstrumentBranches`): with libgraal, GraalVM 25.5's compiler
    fails every compilation it instruments, silently (failures aren't printed
    by default), so the profile printed at exit was empty; the native
    image's compiler stops the process (*"Fatal error: guarantee failed"*).
    Graal compiled for HotSpot (`-XX:-UseJVMCINativeLibrary`) instruments
    them, so `bazel-bin/scheme` runs its JVM with that when one is on
    (`tests/harness/harness.py`, `launcher_vm_args`); with libgraal, and in
    the native launcher, the launcher rejects them (docs/upstream.md).
  - *Options the launcher sets*: `scheme.StackSize` (the evaluation thread's,
    "The evaluation thread") replaced the user's; it is an error that names
    `--stack-size`. `scheme.LibraryPath` as a system property was replaced by
    the `-I` directories; it now comes before them, as the option does.
  - *System properties* (`polyglot.<name>`, `--vm.D...`): Truffle reads
    them as the context is built, and throws `IllegalArgumentException` for
    one it rejects, which the framework printed as a stack trace (status
    255); the launcher reports it as an error, status 1.
  - *The native launcher's VM options*: the isolate's creation applies
    `-Xmx`, `-Xms`, `-Xmn`, `-Xss`, `-D` and `-XX:` options, but takes any
    other and ignores it (`-ea`, `-Xint`, `-verbose:gc`, `-Xlog:gc`, `-Xfoo`).
    In 25.5, `JNI_CreateJavaVM` creates the isolate with the options and
    the C part's `ignoreUnrecognized`, not for a Java `main`
    (`JNIInvocationInterface`). `CEntryPointSnippets`
    (`initializeIsolateInterruptibly1`) hands them to
    `RuntimeOptionParser.parseAndConsumeAllOptions`, which consumes `-D...`
    and `-XX:LogFile=`, then `-XX:...`, `-Djdk.graal....` and the `-X` options
    `XOptions` knows (`-Xmx`, `-Xms`, `-Xmn`, `-Xss`), and returns the rest.
    `CEntryPointSnippets` fails on what is left only in an image built with
    `-H:+StrictRuntimeJavaOptions` (*"Unrecognized option"*). Ours isn't
    (the default: *"When disabled, the VM consumes only the historical
    options ... Java-looking arguments are ... silently ignored by
    JNI_CreateJavaVM / graal_create_isolate"*, `SubstrateOptions`), so the
    rest stays unconsumed and nothing fails (*"GR-73367: Failing here would
    be disruptive to existing/legacy code"*). `RuntimeOptionParser` has a
    list of HotSpot options it ignores with a warning (`-ea`, `-esa`,
    `-Xint`, `-Xmixed`, `-Xbatch`, `-Xcomp`, `-Xverify:all`, `-Xlog:...`,
    the agents, and some `-XX:` ones such as `+TieredCompilation`:
    `consumeCompatibilityOptions`), but it applies the list only in a
    HotSpot-compatibility mode, the system property
    `CREMA_HOTSPOT_OPTION_COMPATIBILITY=true`. With
    `--vm.DCREMA_HOTSPOT_OPTION_COMPATIBILITY=true`, `--vm.Xint` prints
    *"Substrate VM warning: ignoring Java VM option -Xint"* before the
    launcher's error; without it, nothing. That class isn't in the release's
    `svm.src.zip`, and 25.5's SubstrateVM isn't on Maven Central, so it was
    read with `javap -c` from the release's
    `lib/svm/builder/svm-guest-staging.jar`
    (`com.oracle.svm.guest.staging.option`); the rest is from `svm.src.zip`
    (M12-03). The thin launcher keeps `--vm.p=`, `--vm.-module-path=` and
    `--vm.Djava.library.path=` for its JVM mode, which this executable
    doesn't have. `SchemeMain` sees every `--vm.` option and rejects these
    and the ones the isolate ignores, status 1. An `-XX:` option the image doesn't know, a collector's
    included, still stops `JNI_CreateJavaVM` with SubstrateVM's *"Could not
    find option"* (status 255) before any Java code runs: the thin
    launcher's C part asks the isolate to ignore unknown options only with
    `--jvm` (`vmInitArgs.ignoreUnrecognized`), and has no other hook, so a
    clearer message would need a change to `launcher.cc`, which this project
    takes unmodified. The message names the option, and docs/usage.md says
    the collector is chosen at build time. Since 25.6, SubstrateVM reads
    `-XX:+IgnoreUnrecognizedVMOptions` at run time, so
    `--vm.XX:+IgnoreUnrecognizedVMOptions` lets an unknown `-XX:` option
    through, as it does `java`, and `--vm.XX:+PrintFlagsFinal` prints the
    image's options (D11, "GraalVM 25.6").
  - *Argument files (M11-03)*: `--vm.@<file>` is GraalVM's launchers' form of
    `java`'s argument file, `@<file>`, a file of VM options in `java`'s form
    (`-Xmx1g`), separated by white space, with `#` comments, quotes and, in
    quotes, escapes (the JDK's `libjli/args.c`). The options in one take
    effect or fail as the same options given as `--vm.` ones do, on both
    launchers (`//tests:launcher_vm` and `//tests:launcher_vm_native`,
    `argument_files`).
    - *The JVM launcher* passes it to `java` as `@<file>`, as GraalVM's
      launcher scripts do (`sdk/mx.sdk/vm/launcher_template.sh`,
      `process_vm_arg`), and `java` reads it and applies or rejects its
      options as its own (*"Unrecognized option: -Xfoo"*, or *"could not
      open"* for a file there is none of; status 1). It used to pass
      `-@<file>`, which `java` rejected whatever the file held. The
      launcher's defaults (the collector, the compiler threads, Graal
      compiled for HotSpot, the AOT cache) give way to the file's options
      as to the command's, so `bazel-bin/scheme` reads the file too, for
      that alone (`harness.arg_file_options`), and an argument file in
      `JDK_JAVA_OPTIONS`, which `java` also reads: without that, a file's
      `-XX:+UseG1GC` would meet the launcher's `-XX:+UseSerialGC`, and the
      JVM refuses to start with two (*"Multiple garbage collectors
      selected"*). The launcher started with
      `java` names `@<file>` as the option to give `java`.
    - *The native launcher.* The thin launcher's C part reads the file
      (`launcher.cc`, `expand_vm_arg_file`, with `arg_file_next_token`, its
      port of `libjli`'s reader) and creates the isolate with its options,
      so the isolate applies the heap's, the stack's, `-D` and `-XX:` ones,
      and rejects an `-XX:` one it doesn't know, as it does `--vm.` ones. It
      passes the others on unchecked, and the framework gives the launcher
      only `--vm.@<file>`, so `-ea`, `-Xint` or `-verbose:gc` in a file went
      ignored, and an `-Xss` there set the isolate's first thread's stack
      but not the evaluation thread's (#219's follow-up). `SchemeMain` now
      reads the file as the C part does (`ArgumentFile`: `arg_file_next_token`
      state for state, quirks included: a `#` inside an option comments out
      the rest of its line, and the option goes on on the next), and checks
      each option as it checks its `--vm.` form, with the same errors and
      status (1); an `-Xss` or `-XX:StackSize=` there is the evaluation
      thread's stack too. The class path, module path and
      `-Djava.library.path=` that the C part takes out of a file for its JVM
      mode, and drops in this one, are errors, and so is a word that isn't
      an option (`Xmx1g`, or a nested `@<file>`, which the C part doesn't
      expand), which the isolate would ignore. A file the C part can't open
      is its error (*"could not open"*, status 1), before Java runs.
    - *Rejected: the isolate's strict option parsing*
      (`-H:+StrictRuntimeJavaOptions`, an expert native-image option, off by
      default: *"When enabled, supported Java VM options are parsed,
      recognized but unsupported options are rejected"*, 25.5's
      `SubstrateOptions`). It makes the isolate's creation reject
      `-Xint`, `-verbose:gc`, `-Xlog:gc`, an agent and an option it doesn't
      know, wherever they come from. But it takes `-ea` as an option it
      applies, to classes initialized at run time only (`AssertionsSupport`;
      the language's are initialized when the image is built), and
      `-verbose:class` and others likewise, and it can't give the launcher
      an `-Xss`; so the launcher would still read the file, and the
      command line's errors would become the isolate's (status 255, the
      option in `java`'s form) instead of the launcher's. *Rejected:
      reading the isolate's arguments* from
      `jdk.internal.misc.VM.getRuntimeArguments`, which SubstrateVM
      substitutes with the options the isolate was created with: an
      internal API (an `--add-exports` for javac and native-image), and the
      paths the C part drops from the file never reach it.
  - *The tools*: the native launcher is built without them; their options
    were *"Unrecognized argument"*, and now say the JVM launcher has them
    (`abortUnrecognizedArgument`, the framework's hook).
  - *Help topics*: the framework prints the general help for a
    `--help:<topic>` it has none for; the launcher makes that the error
    *"Unrecognized help topic"*, status 2.
  - Checked by `//tests:launcher_vm`, `LauncherTest.processOptionsTakeEffectOrFailClearly`
    and `//tests:launcher_vm_native` (here and on the executors): an option of
    each class, its effect or its error and status.
- **Constant options (M11-07).** The switches fixed for a process, which
  tests and the build set, are Truffle's constant options (25.1's
  `@Option(constant = true)` with a `ConstantOptionKey`), INTERNAL options
  of the language that `--help:scheme:internal` lists (the framework's
  `--help:internal` is deprecated for `--help:[id]:internal`):
  `scheme.Torture=off|shared|owned` (torture mode, "Owned segments"),
  `scheme.PreludeImageFile=<file>` (an image to restore from instead of the
  bundled one, tests) and `scheme.PreludeImageWrite=<file>` (where the
  build's context writes the prelude image, D13). They replace five system
  properties the runtime read into `static final` fields, which nothing
  listed or validated.
  - *How a value is set.* `ConstantOptionKey`'s Javadoc: *"The option value
    is initialized from the system property `-Dpolyglot.<option-name>=<value>`,
    which must be set before the polyglot runtime is initialized (i.e. before
    the containing class is loaded) ... On HotSpot, this means the property
    must be present on the JVM command line. In a GraalVM native image, the
    property is read during image building, so the value is baked into the
    image."* The option processor generates the reading: the static
    initializer of `SchemeLanguageOptionDescriptors` calls
    `initConstantOption`, which converts `System.getProperty("polyglot." +
    name)` with the option's type, or takes the default, and calls
    `setConstantValue`, which throws at image run time. The language's
    packages are initialized when the image is built, that class with them,
    so `-Dpolyglot.scheme.Torture=shared` given to native-image would build a
    torturing image; `//:scheme-native` gives none, so its values are the
    defaults. `getConstantValue()` on a `static final` key folds to a
    constant in compiled code; `SchemeRootNode.TORTURE` and `PreludeImage`'s
    fields read it once anyway. They read it through `SchemeLanguage.constant`,
    which initializes the descriptors' class first: whichever class reads a
    value first gets it, in native-image's order of initialization too.
  - *Validated.* An engine or context may repeat the fixed value
    (`Context.Builder.option`, the launcher's `--scheme.Torture=...`, or the
    `polyglot.scheme.Torture` system property, which every engine reads),
    but not change it: *"Option 'scheme.Torture' is constant and is already
    fixed to 'off'. ... To choose a different value, set
    -Dpolyglot.scheme.Torture=<value> before the polyglot runtime is
    initialized (HotSpot: JVM command line; native image: native-image
    build)"* (`OptionValuesImpl.put`), an `IllegalArgumentException` that the
    launcher reports as it is, status 1. A value the type rejects on the
    command line is the framework's error, status 1. A value it rejects in
    `-Dpolyglot.<name>` throws in the generated static initializer, so the
    first engine fails with an internal error (`ExceptionInInitializerError`,
    status 70) whose printed cause names the value and the valid ones; the
    launcher can't say it better, as the `PolyglotException` of an internal
    error carries no cause (`getCause()` is null).
  - *STABLE and CONSTRAINED.* Each engine of the process takes the system
    property as an option, so an EXPERIMENTAL one would fail every context
    that doesn't allow experimental options. On HotSpot, Truffle applies a
    constant option's system property even to an engine built with
    `useSystemProperties(false)` (*"we still need to apply constant options
    to keep values consistent"*, `PolyglotImpl.createEngineOptions`), so a
    sandboxed (CONSTRAINED) engine of a torture run gets `scheme.Torture`,
    and would refuse an option allowed only up to TRUSTED; a sandboxed
    context can't change it.
  - *One option for both tortures*: `off|shared|owned` instead of two
    booleans, so owned torture without torture, which the two properties
    took and ignored, can't be said. *The write switch* is a build-time tool
    switch, but the build runs the launcher on an empty program with it
    (`prelude_image` in `bazel/java_module.bzl`), a process whose one value
    it is: a constant option fits. *The process-wide `scheme.preludeImage=false`
    is gone*: `-Dpolyglot.scheme.PreludeImage=false`, the per-context option
    as a system property, which every engine reads, turns the image off for
    every context of the process (D13).
  - Checked by `//tests:system_properties` (a lint test: no class of
    `scheme.jar` but the generated descriptors calls `System.getProperty`,
    `getProperties`, `Boolean.getBoolean`, `Integer.getInteger` or
    `Long.getLong`), `LanguageOptionsTest` (the three are the constant
    options, INTERNAL; repeating the value works and changing it is the
    error above), `//tests:launcher_vm` (listed; `--scheme.Torture=shared`
    is an error without `--vm.Dpolyglot.scheme.Torture=shared` and runs
    with it) and `//tests:launcher_vm_native` (the image fixed `off`:
    `--scheme.Torture=shared` and `--vm.Dpolyglot.scheme.Torture=owned` are
    the error).
- The Chrome inspector, DAP, profiler tools (the CPU sampler and tracer,
  the memory tracer, the heap monitor) and coverage tool are optional
  modules (`//bazel:tools_modules`, Maven artifacts at `TRUFFLE_VERSION`
  like Truffle's, D11), which `bazel-bin/scheme` puts on the module path,
  and CI runs a smoke test of each against a Scheme program
  (`//tests:tools`; D13's tags and source sections are what they consume).
  The native launcher is built without them (#219). Insight and the heap
  dump are other artifacts (`org.graalvm.tools:insight-tool`,
  `insight-heap-tool`), not among them: docs/usage.md's tools section says
  what each would need.
- **Native image (M6-06).** `bazel build //:scheme-native` builds `scheme` as
  a native executable with the pinned GraalVM CE's `native-image` and the
  target's C toolchain (`native_library` in `bazel/java_module.bzl`: on the
  executors for a Linux target, here for this machine), from the launcher's
  module path without the tools; since M10-01, as GraalVM's thin launcher
  and the image as a shared library beside it ("VM options"). Truffle's
  runtime on that path makes native-image add Truffle's runtime
  compilation, so the executable
  has the Graal JIT. The language's jar (`scheme.jar`) carries its own configuration
  (`src/runtime/META-INF/native-image/org.r7rs/scheme`), so any embedder's
  image picks it up: the prelude's resources, and build-time initialization
  of the language's packages, as GraalVM's own languages have (the language
  provider and the DSL-generated library exports live in the image heap).
  docs/graalvm-configuration.md audits this configuration, the language's
  registration and options, and its embedding against GraalVM's guidance.
  Static state then keeps its build-time value, the constant options'
  among it ("Constant options", below): a run can't change
  `scheme.Torture`, so torture mode needs the JVM. No reflection
  configuration is needed (D10).
  - The build-time prelude image (D13, M7-05) is read and checked when
    `PreludeImage` is initialized, so at image build time: the checked image,
    its prelude `Source`s included, is in the image heap, the executable
    doesn't read it (nor, when it restores, the prelude files), and the
    resources the executable carries leave it out.
  - **A pre-initialized context (M8-07).** The image is built with
    `-Dpolyglot.image-build-time.PreinitializeContexts=scheme` (25.5's name
    for the deprecated `--engine.PreinitializeContexts`), an option of the
    `//:scheme-native` target, not of the language's jar: native-image
    creates a context at build time, whose `initializeContext` restores the
    prelude image and runs the library bodies, so the standard libraries,
    the interaction environment and the primitives' cells are in the image
    heap. The launcher's context, the first one of the process with the
    default engine, takes it over: Truffle calls
    `SchemeLanguage.patchContext` with the run's Env, which rebinds what
    the context took from the build's:
    - the Env itself (`SchemeContext.patch`), from which the command line,
      the environment variables, files and the current directory, `exit`
      and the options are read when they are used;
    - the console ports, which keep their identity (the prelude's
      `current-output-port` and the other two parameters hold them) and
      write and read the new Env's stdout, stderr and stdin through
      streams that the patch points at them (pre-initialization reads and
      writes none, and the patch flushes standard output's buffer first, so
      nothing is left buffered), and take the run's `scheme.BufferOutput`
      (D10);
    - the library path (`-I`, `scheme.LibraryPath`), which the compiler's
      `Libraries` keeps, with the Env it resolves directories in;
    - the context's `AllocationReporter`.

    Nothing else comes from the build: `current-jiffy` is `System.nanoTime`
    with no saved epoch, `current-second` reads the clock when it's called,
    and initialization reads no environment variable, file or clock (the
    executable's strings name no build path but the linker's object files,
    as without pre-initialization). `ContextPreinitializationTest` checks
    each of these against a pre-initialized context on HotSpot, where
    Truffle pre-initializes one when the same system property is set
    before the polyglot API is first used: through the Context API, and
    through the launcher, a program and the REPL, in child JVMs. A context
    whose `scheme.PreludeImage` is false declines the patch and gets a new
    context. `areOptionsCompatible` has no part in it: it decides whether
    contexts may share code, and this language's don't (`EXCLUSIVE`, no
    sharing layer). Only the default engine's first context is the
    pre-initialized one; an embedder's explicit `Engine`, a second context,
    or an image built without the option starts a context as before. The
    polyglot isolate library is built with the option too, where every
    isolate's first context is the pre-initialized one (D10, "A
    pre-initialized context in the isolate").
  - Code that partial evaluation reaches must not reach a method
    native-image blocklists for runtime compilation. On HotSpot such a path
    only costs code size, but native-image refuses to build: a call through
    a field of a JDK functional interface (it may reach every implementation
    in the image), a root's `getName`, and string concatenation outside a
    `@TruffleBoundary` all failed the first build.
  - **Runtime-compiled methods (M11-09).** native-image compiles every
    method partial evaluation can reach a second time, for the runtime
    compiler, and GraalVM's language jars bound how many: each jar's
    `native-image.properties` adds `-H:MaxRuntimeCompileMethods=<n>`
    (Truffle's runtime 2700, the SimpleLanguage 250, TRegex 900, Sulong
    10000, the tools 100 to 300), native-image adds up the values of every
    jar on the module path (25.5's
    `RuntimeCompilationFeature.checkMaxRuntimeCompiledMethods`), and a
    build with `-H:+EnforceMaxRuntimeCompileMethods` fails after its
    analysis when the count is above the sum. The check is off by default
    (*"Enforce checking of maximum number of methods allowed for runtime
    compilation. Useful for checking in the gate that the number of methods
    does not go up without a good reason."*), so an embedder's image only
    adds our share to its bound. The language's jar declares a share of
    600 (300 until M15-03, below), so `//:scheme-native`'s bound is 3,300,
    and `native_library` (`bazel/java_module.bzl`) enforces the bound in
    every image it builds.
    - *The count* is native-image's own: its build output's *"2,703
      runtime compiled methods"*, and the list
      `-H:+PrintRuntimeCompileMethods` prints, at `79b93dc` and again at
      `1f314fe`: 2,703 on
      Linux x86-64 and 2,694 on macOS arm64 (Linux's 9 more are 7 of
      TruffleString's `TStringOps` string scans, `Math.rint` and
      `Math.copySign`). 732 of them are the language's classes (`scheme.*`,
      288 in `scheme.runtime.value`), the other 1,971 Truffle's (1,875),
      the JDK's and Substrate's.
    - *The margin* was 297 methods over Linux's count (11%), 306 over
      macOS's. Growth by new specializations and primitives, a few methods
      at a time, fits in it; a `@TruffleBoundary` missing in front of a
      Java collection, `BigInteger` arithmetic or string formatting pulls
      in hundreds of methods at once, and fails the build. The share is
      300 rather than the 732 methods of our own classes because the
      shares add up: Truffle's 2,700 is already more than the 1,971 other
      methods, so a share of 732 plus a margin would let the image grow by
      more than 1,000 methods unnoticed. A build that passes the bound
      prints the deepest call path that partial evaluation reaches and
      *"Number of methods for runtime compilation exceeds the allowed
      limit: <count> > 3300"*; raising the share is then the PR's
      decision, with `-H:+PrintRuntimeCompileMethods`'s list as its
      evidence.
    - *A build past the bound fails*: `//tests:compile_bound_native` builds
      the same library with `-H:MaxRuntimeCompileMethods=-1000` added (a
      bound of 2,300: native-image adds negative values too) and passes
      when native-image refuses it with that message, which also shows
      that the language's share is in the sum. It stops after the analysis:
      67 s on the executors, 22 s on this Mac (*"native-image refused 2703
      runtime-compiled methods over a bound of 2000"*, and 2694 here).
    - *Growth, and the share's steps (M15-03).* By `302d63e` (M15-32,
      #428) the count was 2,971 on Linux x86-64 and 2,962 on macOS arm64,
      29 under the bound, with most of M15's SRFIs still to add their Java
      primitives. `-H:+PrintRuntimeCompileMethods` prints the list before
      the bound refuses a build, so `//:schemevm_over_bound`'s build with
      the option added gives it in 85 s on the executors. The lists at
      four commits, diffed by class:

      | Commit | Count | Added since the one before |
      |---|---:|---|
      | `1f314fe` (M11-08) | 2,703 | |
      | `869deba` (M15-02, before M15's primitives) | 2,794 | +91: M13's polyglot nodes (`ForeignNodes` 27, `PolyglotPrimitives` 11), interop of pairs (10) and errors (12), the root's new operations (13) |
      | `4af1a8d` (before M15-32) | 2,936 | +142 |
      | `302d63e` (M15-32) | 2,971 | +35, for 53 primitives (SRFI 143's and 141's) |

      M15's +177 are its SRFIs' primitives: NUM 61 methods for 69
      primitives in 18 node classes, VEC 21 for 171 in 15 and
      `SNumericVector` 25, HASH 24 for 36 in 17 and `SHashTable` 10, STR
      16 for 33 in 13, REC 8 for 7 in 7 and `SBox` 12. So the count grows
      by node class, not by primitive: a class's `invoke`, a DSL node's
      `execute`, those of its specializations too large to inline before
      the analysis (SRFI 143's `FxUnaryNode` adds none of its three, 141's
      `DivisionNode` two and its `fallbackGuard_`), and each helper not
      behind a boundary, about 1.9 methods a class; primitives that share
      a class add none (SRFI 160's 171 are 15 classes, 21 methods). A new
      value type adds its interop exports: 10 methods (`SBox`,
      `SHashTable`), 25 with array messages (`SNumericVector`). Of the
      2,971, 995 are our classes', 368 of them the interop exports of 29
      value types. A `@TruffleBoundary` on a primitive's `invoke` takes it
      out of the count, with whatever only it reaches: on
      `%srfi-27-mrg32k3a-pack-state` and `-random-state`, 2,971 → 2,969.
    - *The decision.* The language's share becomes 600, a bound of 3,300:
      329 over Linux's count, as the 297 of M11-09, so the bound still
      catches hundreds of methods at once. Three rules keep it so:
      1. *A Java primitive costs as few methods as its speed needs* (any
         area's, M15's SRFI groups' most): primitives of one shape share a
         node class, their operation a final field that partial evaluation
         folds (SRFI 143's `FxBinary`, SRFI 160's classes); a cold
         primitive, one that makes or walks a whole structure once, does
         I/O or a system call, or spends its time in a Java library, puts
         its whole `invoke` behind `@TruffleBoundary`; a new Java value
         type costs about 10 methods of interop exports, which its task's
         decision counts.
      2. *A floor of 100.* `//tests:compile_bound_native` fails when the
         count is less than 100 under `//:scheme-native`'s bound, saying
         so, though the image still builds: two PRs in parallel that each
         pass with a few dozen methods still leave the image under its
         bound.
      3. *The PR that crosses the floor raises the share*, by hundreds, to
         a margin of about 300 again, with the per-class diff of
         `-H:+PrintRuntimeCompileMethods`'s lists against this record's as
         its evidence.

      The 9 M15 tasks with primitives so far added about 20 methods each.
      18 more add Java (docs/srfi.md's J and T rows: M15-23, -33, -34,
      -42, -44, -47, -48, -49, -53, -59, -60, -61, -62, -63, -66, -67, -68
      and -77): about 360 at that rate, about 250 with rule 1, which
      leaves the I/O and system ones (M15-61 to -63, -66, -68) near none.
      So the floor comes near M15's end, and the threads group (M16) is
      the next raise. *Rejected:* a share sized to all of M15 (700 to 800:
      a margin of 430 to 530 would pass a missing boundary's 300 methods
      today); boundaries on the merged groups' cold primitives (at most
      about 15 methods, in files their groups own); one interop export
      shared by the value types (perhaps 150 methods, a change to the
      runtime's 29 value types: a follow-up, measured first).
  - Numbers on an Apple M3 Max (16 cores, macOS), median of 10 runs; the
    JVM launcher is the `java` command `bazel-bin/scheme` runs (M6-06;
    since M7-05 the first context restores the prelude image, which D13
    measures against expanding; the native startup rows are M8-07's, below):

    | | Native | JVM |
    |---|---:|---:|
    | `scheme --version` | 10 ms, 15 MB | 228 ms, 251 MB |
    | A hello-world program | 11 ms, 19 MB | 614 ms, 326 MB |
    | ecraven's `fib` (40, 5 runs), steady iteration | 12.4 s | 13.3 s |
    | ecraven's `tak`, steady iteration | 4.7 s | 6.0 s |
    | Peak RSS over 5 iterations of `fib` / `tak` | 149 / 176 MB | 1505 / 1558 MB |

    Native startup with and without the pre-initialized context (M8-07):
    the executable before and after that task, the median of 41 runs
    each, interleaved, wall time and peak RSS:

    | | Without | With |
    |---|---:|---:|
    | `scheme --version` (no context) | 9.8 ms, 14.7 MB | 9.7 ms, 14.8 MB |
    | A hello-world program | 13.1 ms, 22.5 MB | 11.0 ms, 19.4 MB |
    | The REPL, `(+ 1 2)` then end of input | 13.9 ms, 22.8 MB | 12.0 ms, 19.4 MB |

    What a program costs over `--version` drops from 3.3 ms to 1.3 ms
    (restoring the prelude image and running the library bodies is the
    part that goes), and 3 MB of RSS; the executable grows by 1 MB.

    Measured again at M12-11 (`2be9e46`, the thin launcher and
    `libschemevm` built with and without the option, the median of 41
    runs each, interleaved, 1-minute load 9.1 to 9.4), it still pays:
    `--version` 9.8 ms and 16.3 MB without, 9.6 ms and 16.4 MB with; a
    hello-world program 12.3 ms and 24.6 MB without, 10.2 ms and 21.1 MB
    with; `libschemevm.dylib` 54.8 MB without, 55.9 MB with (54,846,496
    and 55,903,296 bytes). So the launcher keeps it, and the polyglot
    isolate library now has it too (D10, "A pre-initialized context in
    the isolate").

    The build takes 50–90 s and about 3 GB on that machine; the
    executable was 55 MB (since M10-01, the library is, and the thin
    launcher 0.1 MB: "VM options"). The JIT compiles in the native launcher as on the
    JVM (`--engine.TraceCompilation` shows the tier-1 compilations), and
    the first `fib` iteration (17.8 s against the JVM's 13.6 s) is the
    only one that is slower.
  - `bazel run //:r7rs -- test --native FILE` runs each conformance section as
    a process of the native launcher, as `ConformanceRunner` runs it, and
    passes what the JVM does (the status block: chibi's suite 1225/1225 and
    Larceny's 2160/2166, its 6 listed exceptions failing), interpreted and
    with `--compile`. The test
    `//tests:conformance_native` fails if it passes anything other than the
    status block.
  - **`--end-status=<n>` (M7-06).** A program that ends exits with 0 by
    default, like one that calls `(exit 0)`, so a process's status alone
    can't tell them apart, and Larceny's two exit-0 sections pass their exit
    test only if the program calls `exit`. `ConformanceRunner` sees the
    difference (`Context.eval` returns, or throws an exit); the launcher
    takes `--end-status=<n>`, the status when the program (or the REPL's
    input) ends without `exit`, and the native runner passes
    `--end-status=99`, so its results mean what the JVM runner's do. R7RS
    §6.14 says only what `exit` communicates (*"If no argument is supplied,
    or if obj is #t, the exit procedure should communicate to the operating
    system that the program exited normally"*), not what a program that
    ends does, so the default (0, as chibi-scheme) and the option are ours
    to choose.
  - CI doesn't build it (D11): the build takes a minute and gigabytes. The
    target and its tests (`//tests:readme_native`,
    `//tests:conformance_native`, `//tests:space_native`,
    `//tests:launcher_vm_native`, `//tests:compile_bound_native`) are
    `manual`; a PR that changes the native-image configuration runs them.
  - On x86-64 Linux the image targets the baseline CPU
    (`-march=compatibility`): with the default target (AVX2) the image
    uses the JDK's `libsimdsort`, whose libm dependency nixpkgs'
    native-image resolved to glibc's static `libm.a` when this was decided
    (M6-06, built in the Nix shell), and linking that into a dynamically
    linked executable failed. The image is now linked by the executors' GCC
    (`toolchains_buildbuddy`, D11), where the default target hasn't been
    tried. The baseline target is also what nixpkgs' own native-image check
    builds with, and makes the executable run on any x86-64 machine.
  - **The native image's collector.** It is a build-time choice,
    native-image's own `--gc=`, which the flag `--//:native_gc` sets
    (`serial`, the default, `epsilon` or `G1`; `native_setting` in
    `bazel/java_module.bzl`). `--//:native_graalvm=oracle` builds the
    executable with Oracle GraalVM's native-image instead of GraalVM CE's,
    at the pinned version (`bazel/graalvm.bzl` downloads it then, and only
    then; D11's one version holds for both), and G1 needs it: with GraalVM
    CE the build fails at analysis, naming the flag to add. Options that
    only the serial collector takes go in the target's `serial_options`,
    which are passed with `--gc=serial` only (there are none today). The
    collector's run-time options are the executable's `--vm.` options, which
    the thin launcher creates the isolate with ("VM options"): G1's
    `--vm.XX:MaxGCPauseMillis=` and `--vm.Xmx512m` run a G1 executable as
    they should. No collector of our
    own, and no change to what the runtime allocates.
    - *What GraalVM says, and what 25.5 does.* The documentation
      ([Memory Management](https://www.graalvm.org/latest/reference-manual/native-image/optimizations-and-performance/MemoryManagement/),
      "latest", whose version selector lists 25.5 first): *"The Serial GC is
      the default GC in GraalVM Native Image"*; *"Oracle GraalVM also
      provides the Garbage-First (G1) garbage collector, which is based on
      the G1 GC from the Java HotSpot VM"*, *"(Not available in GraalVM
      Community Edition.)"*, *"Currently, G1 Garbage Collector can be used
      with Native Image on the Linux AMD64 and AArch64 architectures"*, and
      *"To enable it, pass the option `--gc=G1` to the `native-image`
      builder"*; *"To enable the Epsilon GC, specify the option
      `--gc=epsilon` at image build time"*. [Native Image Build
      Options](https://www.graalvm.org/latest/reference-manual/native-image/overview/Options/):
      `--gc`: *"select native-image garbage collector implementation.
      Allowed values: 'epsilon', 'serial', 'G1'"*, and *"At run time, the
      default prefix is `-XX:`"*. Checked against 25.5.5.0.3 itself: CE's
      `native-image --help` lists only `'epsilon'` and `'serial'` for
      `--gc=`, and `--gc=G1` fails with *"Error: Invalid option '--gc'.
      'G1' is not an accepted value. Accepted values are 'epsilon',
      'serial'."*; Oracle GraalVM's lists `'G1'` too. Its builder accepts G1
      on more than the documentation says (*"The G1 garbage collector
      ('--gc=G1') is currently only supported on Linux/amd64,
      Linux/aarch64, macOS/aarch64, and Windows/amd64."*, `G1Feature` in
      25.5's `svm.src.zip`), and builds and runs `//:scheme-native` with G1
      on macOS AArch64; on Linux x86-64 (the executors) the native tests
      (`conformance_native`, `readme_native`, `space_native`) pass with it.
      G1 needs no isolated compilation (it turns `SupportCompileInIsolates`
      off itself), and neither of our options conflicts with it.
    - *Oracle GraalVM's terms.* Its archives (the downloads page's
      "script-friendly URLs", no license to accept on download) carry the
      GraalVM Free Terms and Conditions (their `LICENSE.txt`, and
      https://www.oracle.com/downloads/licenses/graal-free-license.html),
      which grant the right to *"internally use the unmodified Programs"*
      and to *"redistribute the unmodified Program ... provided that You do
      not charge Your licensees any fees"*; the [downloads
      page](https://www.graalvm.org/downloads/): *"Oracle GraalVM is free
      to use in production and free to redistribute, at no cost, under the
      GraalVM Free Terms and Conditions."* Oracle publishes no checksum
      beside these archives, so the pinned sha256s are of the files as
      downloaded.
    - *Epsilon* never collects (its use is *"very short running
      applications that only allocate a small amount of memory"*, on the
      Memory Management page): a hello-world program or `fib` run as with the
      serial collector, `primes` peaks at about 1 GB, and with `-Xmx512m`
      it ends with an `OutOfMemoryError`.
    - *The serial collector's policies.* SubstrateVM 25.5's serial
      collector sizes its generations with a policy, chosen at run time by
      `-XX:InitialCollectionPolicy=` (the executable's
      `--vm.XX:InitialCollectionPolicy=`; `-XX:PrintFlags=`: *"The garbage
      collection policy. Default: 'Adaptive2'. Former default: 'Adaptive'
      (deprecated). Serial GC only."*; the documentation names only the
      pre-22 `BySpaceAndTime`). `Adaptive2`, ported from HotSpot's parallel
      collector, starts eden at 48 MB, grows it at most 10% a collection,
      tenures after 7 young collections at first and never fewer, and
      aims at a GC time ratio of 1, *"i.e., 50%"* of the time in collection
      (`GC_TIME_RATIO`, `AdaptiveCollectionPolicy2.java`). With a large live
      set that is where it stays: `earley` (1.2 GB live) and `nboyer` (350
      MB) spent 60 to 77% of their time collecting, `paraffins` and `mperm`
      85 to 90%. The native layout isn't the difference: a pair is 16 bytes
      natively (`-XX:+PrintGCSummary`, a loop that conses a million: 16.0
      bytes each, nothing else), against the JVM's 24.
    - *Measured.* The executable at this commit, serial with its default
      policy, with each other policy (`-XX:InitialCollectionPolicy=`), and
      built with G1 (Oracle GraalVM); no `-Xmx`, as a user runs it; ecraven's
      programs at the report's counts, 3 iterations in one process (as
      `bench-report` runs them), and the deep recursions of "Rejected: a 1
      GB minimum heap" (`count` 300,000 deep ×12, a list built and mapped
      1,000,000 deep ×6). Medians of 3 interleaved processes, an Apple M3
      Max shared with other agents, load 3 to 5: the process's wall time, the
      first iteration, peak RSS:

      | | Serial, `Adaptive2` (default) | `Proportionate` | `BySpaceAndTime` | G1 |
      |---|---:|---:|---:|---:|
      | `earley` | 22.7 s; 8.6 s; 3.7 GB | 16.7 s; 7.2 s; 1.4 GB | 15.6 s; 5.9 s; 1.4 GB | 9.8 s; 4.0 s; 10.8 GB |
      | `nboyer` | 13.7 s; 5.7 s; 1.7 GB | 16.8 s; 6.4 s; 0.7 GB | 15.1 s; 5.2 s; 0.8 GB | 6.5 s; 2.2 s; 5.3 GB |
      | `sboyer` | 10.2 s; 3.3 s; 384 MB | 8.0 s; 2.7 s; 339 MB | 6.8 s; 2.4 s; 701 MB | 6.9 s; 2.3 s; 3.6 GB |
      | `paraffins` | 4.4 s; 1.9 s; 1.3 GB | 3.9 s; 1.7 s; 1.0 GB | 1.9 s; 0.38 s; 1.0 GB | 1.2 s; 0.45 s; 1.6 GB |
      | `mperm` | 6.4 s; 1.9 s; 1.3 GB | 5.1 s; 2.1 s; 1.1 GB | 3.5 s; 0.94 s; 1.2 GB | 3.8 s; 1.1 s; 2.4 GB |
      | `graphs` | 9.4 s; 3.2 s; 308 MB | 9.4 s; 3.2 s; 304 MB | 8.7 s; 3.0 s; 532 MB | 9.1 s; 3.1 s; 6.3 GB |
      | `count` 300,000 deep | 0.68 s; 127 ms; 377 MB | 1.10 s; 140 ms; 355 MB | 0.29 s; 81 ms; 492 MB | 0.54 s; 171 ms; 806 MB |
      | the list, 1,000,000 deep | 4.3 s; 1.7 s; 1.0 GB | 5.7 s; 2.0 s; 0.9 GB | 2.4 s; 0.98 s; 0.7 GB | 3.2 s; 1.3 s; 2.2 GB |
      | `divrec` | 1.04 s; 164 MB | 1.03 s; 148 MB | 1.01 s; 371 MB | 1.02 s; 558 MB |
      | `primes` | 0.27 s; 169 MB | 0.27 s; 130 MB | 0.28 s; 351 MB | 0.25 s; 317 MB |
      | `fib` | 1.09 s; 71 MB | 1.06 s; 71 MB | 1.08 s; 71 MB | 1.08 s; 81 MB |

      (`divrec`, `primes` and `fib`: wall time and RSS; their iterations
      are alike.) With a fixed maximum heap, `-Xmx2g` as the comparative
      report runs it (2 interleaved processes), G1 keeps its speed in
      bounded memory: `earley` 9.8 s and 2.2 GB against the default's 26.8
      s and 1.6 GB (its steady state 2.9 s against 8.6), `nboyer` 6.3 s
      and 1.2 GB against 14.4 s and 1.0 GB, `paraffins` 1.6 s against 4.5,
      `graphs` 9.8 s against 9.0 (1.6 GB against 311 MB), `divrec` 367 MB
      against 166. A hello-world program (41 interleaved runs): 8.4 ms and
      19.2 MB with the serial collector (the same as before `--gc=serial`
      was passed), 8.3 ms and 18.9 MB with Epsilon, 9.6 ms and 25.0 MB with
      G1; with `-Xmx512m` alone each runs as without it.
    - *So the default stays.* `Proportionate` (HotSpot's serial
      collector's sizing: the young generation half the old one, a tenuring
      age that falls when survivors overflow) keeps less memory everywhere,
      but makes deep recursions and `nboyer` slower. `BySpaceAndTime` (a
      fixed young generation, a tenth of the maximum heap up to 256 MB,
      and no survivor spaces) is faster on all but `nboyer`, but a program
      that allocates a few hundred MB peaks 200 MB higher (`divrec` 371 MB
      instead of 164): what #189's minimum heap cost, which the constraint
      on a default rules out. G1 is the fastest on large live sets, the
      native `earley` steady state (2.8 s) as fast as the JIT's on the JVM,
      but by growing the heap (its default maximum is a quarter of memory):
      `earley` peaked at 10.8 GB and `graphs`, whose live heap is 56 MB, at
      6.3 GB. None is a default; each is an option a user can pass or build
      (docs/usage.md, "Choosing a garbage collector"). `-XX:+CollectYoungGenerationSeparately`
      did nothing (`earley` 23.0 s, `nboyer` 15.7 s, one process each), and
      the old `Adaptive` policy was slower (`earley` 26.4 s, `nboyer` 19.2
      s) in less memory.
  - **The native interpreter (M10-02).** The Bytecode DSL generates the
    interpreter with tail call handlers (`enableTailCallHandlers`,
    Truffle's "One Compilation per Bytecode Handler"): in a native image
    (`TruffleOptions.AOT`) each instruction's handler is compiled on its
    own, with the interpreter's state in registers, and jumps to the next
    instruction's handler instead of returning to one large dispatch
    loop. The DSL generates it as a second cached interpreter
    (`CachedBytecodeNodeTailCall`), which only a native image runs: on the
    JVM, HotSpot compiles the usual `continueAt` as before ("Calls and
    tail calls", "The host compiler"), so the JVM's interpreter and JIT
    are unchanged. Measured with the native launcher built both ways
    (Apple M3 Max shared with other agents, load 4-10, interleaved, the
    medians): its interpreter (`--engine.Compilation=false`, 45 of
    ecraven's programs at the report's interpreter scale, 3 rounds) 0.62
    times as long (0.31-0.80, `string`, `pi` and `read1`, which hardly
    interpret, 0.97-1.01); with the JIT, at the report's counts (22
    programs, 3 iterations, 3 rounds), the first iteration 0.97 times
    and the steady state 0.99; `--version` 12.5 ms against 12.8 and a
    hello-world program 13.9 against 13.8 (31 runs each); the shared
    library 384 bytes larger.
  - **The native launcher's steady state (M12-04).** M11's report had the
    native launcher's steady state at 2.24 ×fastest against the JVM's 1.74,
    with the same Graal compiler and the serial collector in both. Each
    program's gap was profiled with macOS's `sample` on an executable whose
    library keeps its symbols (native-image's
    `-H:+UnlockExperimentalVMOptions -H:-DeleteLocalSymbols`): code the
    image compiled ahead of time shows by name, runtime-compiled code as
    unknown addresses. That separates three causes: Java code behind a
    `@TruffleBoundary`, which the image compiles ahead of time without
    HotSpot's profiles, inlining and intrinsics; the runtime-compiled
    Scheme code; and the collector (`--vm.XX:+PrintGC`).
    - *A flonum compared with an exact integer, and `exact` of a flonum.*
      90% of `ray`'s native steady state was in `BigInteger`,
      `MutableBigInteger` and `BigDecimal`. `negative?`, `positive?` and a
      comparison of a flonum with a fixnum went to
      `Arithmetic.compareWithExact`, which made the flonum an exact
      rational (`new BigDecimal(d)`, `BigInteger.TEN.pow(scale)`, a gcd)
      and compared it by multiplying `BigInteger`s; `exact` of a flonum
      did the same. HotSpot runs that much faster than an image does
      (its intrinsics for `BigInteger`'s loops and its profiled
      compilation), but it was slow on both. Now `exact` of an
      integer-valued flonum below 2^63 is the fixnum, and any other flonum
      is m·2^e from its bits (m odd, so a non-integer's denominator is
      already in lowest terms: no decimal expansion and no gcd); a flonum
      against a fixnum compares as two flonums when the fixnum is within
      2^53 (where it is one exactly), else against the flonum truncated to
      a `long`; and a flonum below 2^63 against a bignum by the bignum's
      sign. `NativeSteadyStateTest` checks the values against
      `BigDecimal`'s at the edges (2^53, 2^63, 2^64, subnormals) and on
      random flonums. Measured interleaved, `main` (`2be9e46`) and the
      change, 3 processes each, 5 iterations at the report's counts
      (`--scale 0.1`), with an A/A pair of `main` as the noise floor, load
      2.3 to 9.6; the steady state (best of the later iterations, median
      of the processes), native and JVM:

      | | Native: before, A/A, after | JVM: before, A/A, after |
      |---|---:|---:|
      | `ray` | 1.393, 1.402, **0.050** s | 0.822, 0.827, **0.047** s |
      | `simplex` | 0.717, 0.717, **0.118** s | 0.497, 0.497, **0.092** s |
      | `nucleic`, `fibfp`, `pnpoly`, `mbrotZ` | 0.115, 0.030, 0.089, 0.951 s: within 1% | 0.101, 0.072, 0.074, 0.543 s: within 3% |
      | `fib`, `tak`, `deriv`, `browse` | within 3% | within 1% |

      The first iteration: `ray` 1.50 to 0.24 s natively and 1.24 to 0.47
      on the JVM, `simplex` 0.88 to 0.34 and 0.92 to 0.51. `ray` at
      0.05 s is faster than the report's Chez Scheme (0.14 s).
    - *`memv`'s loop.* 54% of `parsing`'s native steady state was in
      `ListVectorPrimitives.Member.find` and `Eqv.eqv`: its scanner's
      `case` clauses of letters have more than `ConstantMember.LIMIT`
      (16) datums, so they call the primitive, whose loop called `eqv?`'s
      generic comparison (its type tests, then the character's) on every
      element, compiled ahead of time without the inlining HotSpot gives
      it. The loop now chooses the comparison from the key once, before
      it starts: a character's code point, the identity of a key that is
      no number, character or boolean (which `eq?` and `eqv?` compare by
      identity), or the generic one. `MemberKeyTest` checks the
      primitives' results. Measured as the arithmetic was (`main`
      `2be9e46`, an A/A pair, 3 processes, load 5.4 to 9.9), the steady
      state: `parsing` natively 0.719 s and 0.705 (A/A) against 0.531, on
      the JVM 0.433 and 0.430 against 0.409; `conform` natively 0.364 and
      0.360 against 0.316 (the JVM's 0.268 and 0.248 against 0.252);
      `compiler`, `scheme`, `dynamic`, `peval`, `slatex` and `browse`
      within the A/A pairs' differences on both.
    - *`case` on long lists of characters.* That loop still walked about
      25 elements for each character `parsing` scanned. `memv` or `memq`
      of a quoted list of more than 16 datums, all characters (up to
      4,096: `ConstantMember.charList`), now compiles to one operation,
      `MemberChar`: a binary search of the list's code points, sorted,
      each with the tail at its first occurrence, which the node makes
      from the literal list the first time it runs (a literal's pairs
      can't change, D1); a key that isn't a character is in no such list.
      `MemberCharTest` checks the instructions and the primitive's values.
      In the same runs as the loop above, `parsing`'s steady state is
      0.443 s natively (the loop alone 0.531, `main` 0.719) and 0.286 s
      on the JVM (0.409, 0.433); the other programs within the A/A pairs'
      differences. The interpreter (`--engine.Compilation=false`, 5
      interleaved JVMs, 10 iterations at a hundredth of the count, the
      median of the last five) takes 0.466 s against `main`'s 0.488, the
      first iteration 1.075 against 1.071; the native interpreter 0.519
      against 0.549 (3 processes). The operation adds a case to the
      bytecode interpreter: `continueAt`'s host compilations
      (`-Djdk.graal.PrintCompilation=true`, interpreted `parsing`) are the
      same sizes as `main`'s within their run-to-run spread (40.4-40.7 KB
      of bytecode against 40.4-40.7, 14-16 KB of code against 14-16).
    - *Indirect calls: `graphs`' (M12-04), and what is left (M13-05).* `graphs` folds with many
      different closures (`fold`, `vector-fold`, `gnatural-fold`), so its
      call sites go megamorphic and call through an `IndirectCallNode`.
      With argument type speculation on (the engine's default), each such
      call runs `OptimizedCallTarget.profileIndirectArguments` and
      `profileArguments` behind a boundary, and SubstrateVM's
      `compiledIndirectEntryReturnObject`, which checks the arguments
      against the callee's profile: all compiled ahead of time, about 30%
      of `graphs`' native steady state (`profileArguments` alone 18%).
      `--experimental-options --engine.ArgumentTypeSpeculation=false`
      takes `graphs` from 3.30 to 2.10 s natively and from 2.18 to 1.6 on
      the JVM, but it takes the typed arguments from every compiled call:
      natively `fib` 0.36 to 0.67 s, `tak` 0.94 to 2.13, `mbrotZ` 0.99 to
      1.20 (interleaved, 2 processes each). So the default stays; the
      option is internal and experimental anyway, and an embedder's
      engine wouldn't take a default of the launcher's. What would help
      `graphs` is fewer megamorphic sites (its folds split per caller, as
      Truffle does when a site reports polymorphism) rather than cheaper
      indirect calls. M12-05 found its two: caches of later tail calls,
      which don't report, seeing 9 to 12 procedures past their limit of 8;
      with 12 ("Calls and tail calls"), `graphs` takes 1.72 s natively
      instead of 3.16, and 1.67 on the JVM instead of 2.12.
      M13-05 counted every indirect call per site, in a test build with
      a counter at each `IndirectCallNode` call (the call sites', the
      trampolines' and the prompts' resumptions), over 5 iterations of
      each of ecraven's 57 programs at the report's counts. `graphs`
      makes none now. Only four programs make more than a thousand an
      iteration (the rest: `equal` 1,000, `nucleic` 103, `conform` 5, the
      others none): `scheme` 1,959,983 (its closure compiler: `comp-vals`'
      later tail calls, 13 `gen-*` procedures past a cache of 12,
      1,009,980; `gen-combination-2`'s closure's `(arg2 rte)`, 870,003),
      `dynamic` 706,931 (`instantiate-type`'s type constructors,
      `dynamic-parse-expression`'s dispatch over 14 parsers, `map`'s
      procedure), `peval` 277,599 (one copy of `map`'s loop that its
      callers share, mapping `const-value`, `alpha` and `bs`, 215,200;
      `constant-fold-global`'s folders, 62,399) and `compiler` 234,164
      (the `gen-gvm-instr` loop's dispatch over 29 procedures). At most
      5.6 million a second of the steady state (`scheme`'s), where M12-04
      found `graphs`' calls at 30% of its native time. Taking four in
      five of `dynamic`'s and half of `scheme`'s direct, by keeping the
      trampolines' entries past their limit, changed no program's time
      beyond the A/A pairs' spread, JIT or native ("Calls and tail
      calls", *Measured and not kept: a cache past its limit keeping what
      it holds*), so what is left costs these programs less than a few
      percent, and stays: argument type speculation on, the caches as
      they are.
    - *Fixed (M12-12): `parsing`'s recompilations.* The native launcher
      invalidated `parsing`'s large compilations (`parse-data`,
      `parse-datum`, `parse-list2`: 10,000 to 23,000 nodes, 1.0 to 1.6 s
      each to compile) 8 or 9 times a run, where HotSpot reported 7 or 8
      null-check traps in the JVM's, so its iterations waited for
      recompilations.
      An image built with `-H:+IncludeNodeSourcePositions`, run with
      `--compiler.NodeSourcePositions --engine.TraceTransferToInterpreter`,
      showed each as a `NullCheckException` deoptimization
      (`InvalidateReprofile`, with a speculation) at `BoxRef`'s `box.value`
      or `LoadCaptured`'s `closure.captured`, in a procedure called from a
      trampoline's loop of tail calls, that resumed the interpreter before
      the loop's first call. The null didn't exist: the guard could only
      fail. `BoxRef`, `BoxSet`, `LoadCaptured` and `PatchCaptured` each had
      one specialization of a typed operand, so the DSL cast the operand
      (`(Box) operand`), and Graal compiles a cast that no profile says is
      never null into a branch for null; the field read then has, on that
      branch, a null check whose condition is the constant `true`. The
      branch never runs, but `SpeculativeGuardMovementPhase` took the
      constant for loop-invariant and moved the guard out of the
      trampoline's loop, to before it, where it failed at once. The failed
      speculation keeps the recompilation from moving it, but the log is a
      call target's, so each root that inlined such a loop paid once (the
      M10-06 pattern of D1, "Representations chosen outside loops", with a
      guard that fails everywhere instead of on Latin-1 strings). Graal's
      side is in docs/upstream.md, "A guard that can only fail is moved out
      of its loop". The four operations now have a fallback, so the DSL
      tests the operand's type (`instanceof`, false for null) instead of
      casting it, and the compiled code has no branch for null; the
      fallback throws `shouldNotReachHere`, and only the interpreter pays
      for the test (a state read and the `instanceof`).
      `TrampolineLoopRecompilationTest` checks that a box read in a
      trampoline's loop doesn't invalidate the root that inlines it.
      Measured (`parsing` at its count, 2,500, 5 iterations a process, the
      native launcher with `--vm.Xmx2g` and the JVM launcher's options with
      `-Xmx2g`, before and after on one Apple M3 Max, 6 rounds interleaved
      ABBA so each round has an A/A pair, at a 1-minute load of 4.3 to 9.8
      while another agent's benchmarks ran; 7 runs whose load passed 10 left
      out; medians, the steady state being the best of iterations 2 to 5):
      natively, invalidations 8 or 9 a run → 3 or 4 (none a null check: a
      branch profile's first `TransferToInterpreter` in `scanchar` and the
      benchmark loop's OSR exit), deoptimized frames 38 to 61 → 8 to 12,
      compilations 98 to 101 → 85 to 88, the first iteration 4.32 → 3.76 s
      (0.87×) and the steady state 3.09 → 3.05 s (0.99×, inside the A/A
      pairs' spread of 2.4%); on the JVM, HotSpot's null-check traps in
      Truffle code 7 or 8 → 1 or 2, compilations 113 to 115 → 99 or 100,
      the first iteration 3.42 → 3.17 s (0.93×) and the steady state 2.68 →
      2.55 s (0.95×; A/A median 1%, but up to 26% under that load). The
      recompilations had fallen in the first iteration, which is where the
      time came back.
      - *How it was found.* HotSpot's `-Xlog:deoptimization=debug`
        reported the traps (`null_check`, at `OptimizedDirectCallNode.call`
        bci 23, the inlined call's frame state), and
        `-Djdk.graal.SpeculativeGuardMovement=false` made them go away.
        `--vm.Djdk.graal.Dump=SpeculativeGuardMovementPhase:4` with
        `--vm.Djdk.graal.MethodFilter=parse-datum,...` dumps each
        compilation's graph just before and after that phase (a few tens
        of MB a compilation, rather than gigabytes at `Dump=:2`); comparing
        the two graphs' `GuardNode`s (a short reader of the BGV format, no
        IGV) found, in every first compilation of a `parse-*` root, exactly
        one guard the phase had moved with a constant condition: the
        `BoxRef` or `LoadCaptured` null check, moved from the `Begin` of the
        cast's null branch to the merge before the trampoline's loop. The
        recompilations had none. The other guards it moved (the casts'
        type checks, `captured`'s bounds checks, `SString.compare`'s null
        checks inside its wide loops) test real values and pass. Native
        image runs take `--vm.Djdk.graal.Dump` too, but not the phase's
        `Log`.
    - *Not changed: the collector, for programs that keep a large heap.*
      `earley`, `paraffins`, `mperm`, `nboyer`, `sboyer` and `gcbench`
      spend most of their native time collecting: at `--vm.Xmx2g` per
      process (5 iterations), `earley` 41 s of about 50, `nboyer` 16,
      `mperm` 7, `sboyer` 7, `paraffins` 5, against the JVM's few
      tenths. `earley`'s profile is 57% `GreyToBlackObjRefVisitor`, its
      log 108 young collections of 300 to 440 ms (36 s) against 7 full
      ones (7 s). The default policy (`Adaptive2`, "The native image's
      collector", above) starts eden at 48 MB, grows it at most 10% a
      collection, and never tenures in fewer than 7 young collections,
      so a structure that lives long is copied up to 7 times; HotSpot's
      serial collector at `-Xmx2g` has a fixed young generation of about
      680 MB and promotes what overflows its survivor space. Measured
      (the executable at `f4fc307`, interleaved, 2 processes each, 5
      iterations at the report's counts, load 1.8 to 9.3; the steady
      state, and peak RSS):

      | | `Adaptive2` (default) | `BySpaceAndTime` | `BySpaceAndTime`, `-Xmn128m` | `BySpaceAndTime`, `-Xmn64m` |
      |---|---:|---:|---:|---:|
      | *No `-Xmx`, as a user runs it (the default's A/A pair: `earley` 4.25 and 3.31 s, `gcbench` 1.23 and 1.05, the rest within 4%)* | | | | |
      | `earley` | 4.25 s; 4.0 GB | 4.11 s; 1.6 GB | 4.22 s; 1.7 GB | 4.39 s; 1.7 GB |
      | `paraffins` | 0.82 s; 1.4 GB | 0.37 s; 1.6 GB | 0.48 s; 1.2 GB | 0.52 s; 1.3 GB |
      | `mperm` | 0.82 s; 1.4 GB | 0.60 s; 1.2 GB | 0.74 s; 1.1 GB | 1.15 s; 1.0 GB |
      | `nboyer` | 3.33 s; 2.4 GB | 4.51 s; 0.8 GB | 4.99 s; 0.7 GB | 5.01 s; 0.6 GB |
      | `sboyer` | 3.30 s; 391 MB | 2.07 s; 737 MB | 2.20 s; 479 MB | 2.18 s; 416 MB |
      | `gcbench` | 1.23 s; 623 MB | 0.87 s; 798 MB | 1.00 s; 504 MB | 1.35 s; 491 MB |
      | `graphs` | 3.18 s; 325 MB | 2.80 s; 578 MB | 2.96 s; 443 MB | 2.99 s; 355 MB |
      | `divrec`, `primes` | 165, 168 MB | 371, 351 MB | 243, 224 MB | 180, 161 MB |
      | `browse`, `dynamic`, `parsing` | 303, 548, 612 MB | 505, 853, 865 MB | 378, 791, 775 MB | 308, 650, 631 MB |
      | *`--vm.Xmx2g`, as the report runs it* | | | | |
      | `earley` | 8.18 s | 3.18 s | | |
      | `paraffins` | 0.76 s | 0.30 s | | |
      | `sboyer` | 3.24 s | 2.04 s | | |
      | `nboyer` | 4.27 s | 4.82 s | | |
      | `divrec`, `primes`, `browse` | 167, 170, 318 MB | 319, 299, 464 MB | | |

      The other programs' times (`fib`, `deriv`, `peval`, `browse`,
      `dynamic`, `parsing`, `divrec`, `primes`) were the same under every
      policy, and so were `--version` and a hello-world program (21
      interleaved runs: 8.4 and 9.0 ms, 15.7 and 20.7 MB, with either
      policy). `--vm.Xmx64m` and `--vm.Xmx300m` run with
      `BySpaceAndTime` as without it. So `BySpaceAndTime` is up to 2.6
      times as fast on these programs, and keeps `earley`'s and
      `nboyer`'s heaps far smaller without a maximum, but its fixed
      young generation (a tenth of the maximum heap, at most 256 MB, and
      twice that before a full collection) costs a program that
      allocates moderately 130 to 300 MB of RSS (`divrec` 371 MB instead
      of 165), and `nboyer` is 35% slower: the cost #189's minimum heap
      had, which rules it out as the default. A smaller young generation
      takes the memory back and the speed with it (`-Xmn64m`: `mperm`
      and `gcbench` slower than the default). Native-image's build-time
      alternatives didn't win either: `-H:MaxSurvivorSpaces=1`
      (`earley` 4.6 s and `sboyer` 2.1 at `-Xmx2g`, but `paraffins` 0.74
      against 0.45, one process each) and CE's `-O3`
      (no gain beyond noise; GraalVM's documentation says it is `-O2` in
      CE, though the build reports level 3 and the library grows from 56
      to 88 MB). `BySpaceAndTime` is the flag docs/usage.md recommends
      for programs that allocate and keep a lot, next to G1 (Oracle
      GraalVM's native-image only, "The native image's collector").
      Oracle GraalVM's profile-guided optimization (`--pgo`) and
      ML-inferred profiles are also Oracle-only, and weren't tried.
    - *`compiler`, `matrix` and `dynamic` (M13-08).* M12's report had
      the native launcher's steady state behind the JVM's on all three
      (`compiler` 0.66 against 0.55 s, `matrix` 0.34 against 0.27,
      `dynamic` 0.43 against 0.29). Each was profiled as `parsing` was
      (M12-04, above): macOS's `sample` of the steady state (iterations 5
      to 12 of 40 at the report's counts) on an executable whose library
      keeps its symbols, the native launcher's `--vm.XX:+PrintGC` against
      the JVM's `-Xlog:gc`, and `--vm.XX:+TraceCodeCache` and
      `--engine.TraceCompilation` for the compilations; on a quiet machine
      (a 1-minute load of 6.3 to 8.2). The share of the evaluation thread's
      samples, natively:

      | | Runtime-compiled code | `memq`, `assv` (`Member.find`) | Collection | `map`'s and `apply`'s lists | Waiting on the VM's mutex | Other code behind boundaries |
      |---|--:|--:|--:|--:|--:|--:|
      | `compiler` | 59% | 11% | 5% | 3% | 3% | 20% |
      | `matrix` | 77% | | 2% | 9% | | 12% |
      | `dynamic` | 29% | 16% | 12% | 6% | 7% | 29% (the reader 17%) |

      - *`memq` and `assv`.* `dynamic` looks every variable up with `assv`
        in an association list that grows with each definition read
        (`dynamic-top-level-env`), and `compiler` walks its declarations
        and environments with `memq` and `assq`. The primitives' loop
        (`ListVectorPrimitives.Member.find`, behind a `@TruffleBoundary`)
        is compiled ahead of time in the native image, without the
        profile and inlining HotSpot gives it on the JVM. *Measured and
        not kept:* a loop without a boundary for a key compared by
        identity or by its code point (`memq`, `assq`, and `memv` and
        `assv` of anything but a number), which the Truffle compiler
        compiles with each caller, natively as on the JVM. Against the
        same build without it (4 interleaved rounds with an A/A copy, 5
        iterations at the report's counts, load 6.8-8.2), the steady
        state: `dynamic` 0.94 natively (A/A 1.02) and 1.03 on the JVM
        (1.02), but `compiler` 1.05 natively (0.97) and 1.11 on the JVM
        (1.03), `matrix` unchanged; `bench-check`'s 20 JIT programs (2
        rounds, load 3.9-7.6) a geometric mean of 1.01 on the JVM and 1.00
        natively. The walks stay behind the boundary.
      - *The reader.* `dynamic` reads its input file in each iteration,
        with the reader behind boundaries: most of the 29% of other
        boundaries in its row above.
      - *The collector.* With the serial collector's default policy
        (`Adaptive2`, "Not changed: the collector, ...", above) the native
        launcher collected 116 times in 10 iterations of `dynamic` (558 ms
        of pauses) against the JVM's 12 (146 ms), and 227 times in
        `compiler` (454 ms) against 16 (287 ms); `matrix` 126 (91 ms)
        against 24 (100 ms). M12-04 measured the policies on `dynamic`
        (above): its time was the same under each, so the default stays.
      - *`map`'s and `apply`'s lists.* `map` over two lists called its
        procedure with `apply` (`Lists.toArray`, an `ArrayList`,
        `Apply.tailCall`, and the circular-list check): 9% of `matrix`'s
        native steady state, and `equiv!`'s in `dynamic`. `map`
        and `for-each` now have a loop for two lists (bench/README.md,
        "`compiler`, `matrix` and `dynamic`"), which takes `matrix`'s
        native steady state from 0.244 to 0.204 s and `dynamic`'s from
        0.396 to 0.343.
      - *The rest.* `matrix`'s native gap after that is in runtime-compiled
        code (0.204 s against the JVM's 0.183), with `reverse` (3%) and
        `make-vector`'s fill (3%) behind boundaries. `compiler`'s native
        iterations are still falling at the tenth (0.39 s, the JVM's 0.26),
        with 958 code installations in its first 5. The waits on the VM's
        mutex (`RuntimeVMMutex`, in SubstrateVM's safepoint and thread
        code) grew to 12-31% of the samples under load, which is why these
        profiles were taken on a quiet machine.
      - *So:* `matrix`'s gap was mostly `apply`'s lists (fixed); `dynamic`'s
        is the association-list walks and the reader, compiled ahead of
        time, and its collections (12%, which no policy shortened);
        `compiler`'s the same walks and its slower warm-up. Those are
        recorded here.
  - **Rejected: a 1 GB minimum heap for the native launcher (#189).** The
    image was built for a while with `-R:MinHeapSize=1g`, a default for the
    executable's minimum heap that its own `-Xms` or `-XX:MinHeapSize=`
    replaces, and is built with native-image's defaults again. Native-image's
    serial collector (CE's only one but Epsilon) sizes the young generation
    with its `Adaptive2` policy, which starts it at a third of the initial
    heap: 128 MB, or the minimum heap if that is larger. So eden starts at
    48 MB, and the 1 GB minimum started it at 384 MB. The policy grows it
    later (`nboyer` and `earley` reach about 1 GB either way); a first run
    is what a small one costs.
    - *Why it was reverted.* An `-Xmx` below 1 GB then needed an `-Xms` no
      larger than it: native-image refuses a minimum heap above a maximum
      that was given (`The specified minimum heap size (1g) must not be
      larger than the maximum heap size`), so `scheme-native -Xmx512m
      file.scm` refused to start. (A maximum it chooses itself, from the
      machine's memory, bounds the minimum instead, and nothing fails.)
      And a program that allocates moderately (more than 48 MB, less than
      a few hundred) peaked about three times as high: `divrec` and
      `primes` at 480 MB instead of 165, and the comparative report's
      native median peak RSS was 484 MB instead of 181.
      A user whose programs are deep recursions can pass `--vm.Xms1g` (or
      `--vm.XX:MinHeapSize=1g`) to the executable, which gives the same first
      runs (docs/usage.md, "Native image"). The options can only be set as
      the isolate starts, so a minimum of the launcher's own would be a
      default VM argument of the thin launcher (`LAUNCHER_DEFAULT_VM_ARGS`):
      the same default as #189's, with the same costs.
    - *What it was for.* After M9-01, a deep recursion's first run is mostly
      collections ("Stack-depth spill", *After M9-01*): each one scans the
      whole Java stack, up to the spill limit's 30 MB of frames, and copies
      the frames that the descent keeps live (an interpreted call allocates
      about 230 bytes, and a frame that spills about 100 more: its segment,
      its list cell, and the call that resumes it). Fewer collections do
      less of both.
    - *Measured.* The executable without and with it, built from the same
      commit (`main` at `4ab9edc`), on an Apple M3 Max shared with other
      agents (load 3 to 12); medians of 5 interleaved processes each: the
      first iteration, the median of the later ones, the process's wall
      time, its collections (from `-XX:+PrintGC`) and peak RSS:

      | | Default (eden 48 MB) | 1 GB minimum (eden 384 MB) |
      |---|---:|---:|
      | `count` 300,000 deep ×12 | 133 ms, then 36 ms; 0.61 s; 11 collections, 393 ms; 359 MB | 86 ms, then 6 ms; 0.30 s; 2, 62 ms; 611 MB |
      | build a list and `map` it, 1,000,000 deep, ×6 | 1.70 s, then 506 ms; 4.53 s; 24, 3.45 s; 1.0 GB | 0.63 s, then 422 ms; 2.48 s; 8, 1.38 s; 1.0 GB |
      | `count` 10,000,000 deep ×3 | 10.7 s, then 4.1 s; 19.0 s; 36, 15.5 s; 4.8 GB | 6.1 s, then 3.9 s; 14.0 s; 14, 11.0 s; 5.6 GB |
      | `nboyer` ×3 | 5.78 s, then 4.17 s; 14.2 s; 52, 8.7 s; 1.7 GB | 4.51 s, then 4.04 s; 12.6 s; 23, 6.8 s; 1.9 GB |
      | `earley` ×3 | 8.63 s, then 6.96 s; 22.6 s; 41, 17.3 s; 3.7 GB | 7.22 s, then 7.48 s; 22.2 s; 17, 16.9 s; 4.0 GB |
      | `divrec` ×6 | 367 ms, then 325 ms; 2.03 s; 95, 23 ms; 165 MB | 357 ms, then 312 ms; 1.97 s; 13, 9 ms; 480 MB |
      | `primes` ×5 | 117 ms, then 74 ms; 0.43 s; 19, 11 ms; 169 MB | 125 ms, then 74 ms; 0.44 s; 3, 3 ms; 479 MB |
      | `ack(3,12)` ×4, `fib` ×3 | 1.18 s and 1.79 s first; no collection; 73 and 71 MB | 1.17 s and 1.85 s; the same |
      | A hello-world program (41 runs) | 10.1 ms, 19.1 MB | 9.9 ms, 19.1 MB |

      The spills are the same (`count` 300,000 deep: 13, then 4 to 6, then
      1 or 2; the list: 86, then 17 to 22, then 12). In the 300,000-deep
      `count`, a collection while the stack is deep still pauses 30 to 60
      ms, but with the 1 GB minimum the first iteration has none. A program
      that allocates less than eden's 384 MB in all never collects, and one
      that allocates more peaks with eden full: the deep recursions and
      `nboyer` and `earley` 0.1 to 0.8 GB higher. Programs that allocate
      little are unchanged (a hello-world program 19 MB, `fib` and `ack`
      72 MB). On this machine the JVM launcher's own young generation (the
      serial collector, a third of the JVM's initial heap, 1/64 of memory)
      is larger.
    - *The compilation isolates.* The JIT compiles in isolates of their own
      (`CompileInIsolates`), which take the image's option defaults, not
      the command line's, so a build-time 1 GB minimum gave each one a
      384 MB eden too: `divrec` peaked at 787 MB instead of the 476 MB of
      the same minimum given as `-Xms1g`, with the same collections in the
      program's heap. #189 also passed them `-XX:MinHeapSize=0`
      (`-R:CompilationIsolateOptions`), the default, and the two agreed
      (480 MB). A minimum given on the command line doesn't reach them.
    - *Other sizes.* The same programs with the minimum given
      as `-Xms` (5 interleaved processes each, the first iteration, wall
      time and peak RSS):

      | Minimum heap (eden) | `count` 300,000 deep | the list | `count` 10M | `nboyer` | `earley` | `divrec`, `primes` |
      |---|---:|---:|---:|---:|---:|---:|
      | none (48 MB) | 137 ms; 0.63 s; 372 MB | 1.82 s; 4.42 s; 1.0 GB | 11.9 s; 20.7 s | 6.27 s; 15.3 s | 9.01 s; 23.7 s | 168 MB |
      | 256 MB (96 MB) | 125 ms; 0.50 s; 384 MB | 1.76 s; 4.28 s; 1.1 GB | 8.9 s; 16.7 s | 6.21 s; 15.5 s | 9.52 s; 23.0 s | 190 MB |
      | 512 MB (192 MB) | 88 ms; 0.40 s; 466 MB | 1.12 s; 3.07 s; 1.0 GB | 7.9 s; 15.6 s | 5.32 s; 13.6 s | 9.61 s; 24.7 s | 285 MB |
      | 1 GB (384 MB) | 86 ms; 0.29 s; 567 MB | 0.67 s; 2.34 s; 1.0 GB | 6.5 s; 14.3 s | 4.68 s; 12.8 s | 7.46 s; 22.6 s | 477 MB |
      | 2 GB (768 MB) | 86 ms; 0.29 s; 932 MB | 0.68 s; 1.79 s; 1.2 GB | 7.2 s; 11.8 s | 4.30 s; 11.6 s | 5.95 s; 16.4 s | 868 MB |

      512 MB gets half of what 1 GB does for the list and costs a program
      that allocates 285 MB; 2 GB gains on the long runs but costs 870 MB.
      No survivor spaces (`-H:MaxSurvivorSpaces=0`: what survives a young
      collection goes to the old generation at once, so the descent's
      frames are copied once, not up to the initial tenuring threshold's 7
      times)
      made the list's run 1.3 times as long and `earley`'s first iteration
      2.9 times (one process each), from the full collections of an old
      generation that fills with what a later young collection would have
      freed; one survivor space didn't help either. `-Xmn` and
      `-XX:MaxNewSize` only bound the young generation, and the launcher
      can't set any of these options in the process: they are fixed when
      it starts (the framework's `--vm.XX:MinHeapSize` failed, *immutable*,
      until the thin launcher created the isolate with them, "VM options").
    - *Allocation per spilled frame.* Measured with `-XX:+PrintGCSummary`
      (interpreted only, `scheme.SpillDepth`): an interpreted call of
      `count` allocates 234 bytes, and one that spills 337. A spill copies
      no frame: a suspended interpreted frame is already on the heap, and
      the root prompt resumes its spill's segments in place ("Owned
      segments"); of the 100 bytes, the segment and its list cell are 40,
      the rest the call that resumes it (its arguments, the continuation
      root's frame, the `Resumption`). A compiled frame that spills is
      materialized then (about 200 to 300 bytes). Taking the 40 bytes off
      would make 40% fewer of the spill's own allocations, and about a
      tenth fewer of a deep interpreted descent's, against the third as
      many collections of a 1 GB minimum heap above, so they stay.
  - Limits: the tools (inspector, DAP, profilers, coverage) are only on the JVM
    launcher (`bazel-bin/scheme`); the executable is for its target platform
    (this machine's by default, Linux x86-64 on the executors with
    `--platforms=//bazel/platforms:linux_x86_64`, as the tests build it: D11);
    and there is no auxiliary engine cache in the image (only the first
    context is pre-initialized: any other restores the prelude image and
    runs the library bodies).
- Why: Truffle languages get debugging, profiling and engine tuning from
  the platform; a hand-written launcher would have to re-implement or forgo
  all of it.


### D18. Syntax errors for R7RS §4–5's "it is an error" cases

Where R7RS §4–5 says a program "is an error" and the expander can tell at
expansion time, cheaply, it is a syntax error; otherwise the program does
what its expansion does. Found in the §4–5 audit, against the spec and its
errata (r7rs.org):

| R7RS | "It is an error ..." | Here |
|---|---|---|
| §2.4 | circular references in code, except in literals | syntax error (D9) |
| §3.4, §4.1.2 | altering a constant (the value of a literal expression) with a mutation procedure like `set-car!` or `string-set!` | error when the mutation runs on a literal string, vector or bytevector (each flagged immutable) or a literal's pair (a `LiteralPair`, which `set-car!`, `set-cdr!` and `list-set!` refuse; D1, D9) |
| §4.1.4, §5.3 | a variable more than once in `lambda`'s or `define-values`' formals | syntax error, at the top level too (`define-values` receives its values with a `lambda` of its formals) |
| §5.3.2 | defining the same identifier more than once in a body | syntax error |
| §5.5 | the same identifier as two field names, or as two accessor/modifier names | syntax error, at the top level too (the type's definition holds a never-called `lambda` of each) |
| §5.5 | a constructor field that isn't a field name | error when the definition runs |
| §4.3.2 | the same pattern variable twice in a pattern | syntax error |
| §4.3.2, §7.1.5 | a pattern variable followed in a template by more ellipses than in its pattern; an ellipsis after a template element that already ends in one (`(a ... ...)`) | accepted, with SRFI 149's meaning (D3, "Template extensions"): `(srfi 149)` re-exports this `syntax-rules` |
| §4.3.2 | a subtemplate followed by an ellipsis with no pattern variable that its pattern follows by as many | syntax error, when a use's template is instantiated |
| §5.2 | `set!` of an imported binding | syntax error (D7) |
| §5.4 | a definition that changes the meaning of the forms that determined it (`(define define 3)`, `(begin (define begin list))` in a body) | accepted: the definition binds the identifier for the whole body, the forms already classified keep their meaning |
| §4.2.2, §5.3.2 | referring to a `letrec`/`letrec*`/internal-definition variable before its init | not checked: the value is the unspecified "undefined" object |

- Why: an error at expansion costs nothing at run time and points at the
  mistake; the cases left alone would need a run-time check on every
  reference (`letrec` restriction) or a second classification pass (§5.4).

### D19. Differential fuzzing against chibi-scheme

`bazel run //:r7rs -- fuzz` (`tests/fuzz/`, README.md) generates random
programs, runs them under chibi-scheme and under ours in any of the
conformance tests' modes, and minimises and saves those whose stdout or exit
status differ; `//tests/fuzz:fuzz_smoke` runs a fixed seed's 300 on every
commit, so the generator and the driver keep working.

- **A difference must mean a bug.** The generator is type-directed and
  produces only programs R7RS gives one meaning: guarded indices, divisors
  and ranges (no "it is an error", D9, D18), at most one argument of a call
  that leaves non-locally (the order of evaluation is unspecified), no
  side effects that order could reveal, and nothing written whose external
  representation R7RS leaves open (procedures, records, `eof`, error
  objects).
- **R7RS decides, not chibi-scheme** (as for `tests/diff`). Where chibi-scheme
  departs from R7RS, the generator stays clear of it, or, for two printing
  differences every program would hit (`1e+21` without a decimal point, and
  `-1/-4611686018427387904`), the driver undoes them in chibi-scheme's
  stdout; README.md lists each with the R7RS text. Bytevectors' bytes in
  hexadecimal are allowed notation, and undone the same way.
- **Minimised programs** are delta-debugged over the top-level forms and the
  tree. A smaller program counts only if it differs the same way and writes
  nothing the original didn't among what R7RS leaves open (`#<...>`, NaNs,
  complex numbers), so the reduction doesn't drift to another difference.
- *Rejected:* comparing with a tolerance or normalising our output, which
  would hide our bugs; a model interpreter in Python, which would be a third
  implementation to keep right.

### D20. Polyglot: the `(graalvm polyglot)` library

Scheme code reaches other GraalVM languages and Java through one library,
`(graalvm polyglot)`, as GraalVM intends a Truffle language to; until now D10
kept Scheme out of both. It is opt-in: a program sees none of it unless it
imports it, so R7RS programs, the conformance suites and the interaction
environment are unchanged (the primitives behind it are `%`-names of
`(r7rs %primitives)`, renamed on export). Everything goes through
`TruffleLanguage.Env` and `InteropLibrary`, under the permissions the
embedder gives the context; nothing reads Java by reflection (D10, D17).

**The procedures.** Language ids, binding names and member names are strings
or symbols.

| Procedure | Truffle API | |
|---|---|---|
| `(polyglot-eval language source)` | `Env.parsePublic(Source)`, then its call target | Evaluates `source` (a string) in another language and returns its value (below, "Values"). |
| `(polyglot-eval-file language path)` | `Env.getPublicTruffleFile`, `Source.newBuilder(language, file)`, `parsePublic` | The same for a file. Reading it needs the context's IO permission; failing to is a file error (`file-error?`). |
| `(polyglot-language-available? language)` | `Env.getPublicLanguages()`, `Env.isPolyglotEvalAllowed(LanguageInfo)` | Whether `polyglot-eval` may evaluate that language here. |
| `(polyglot-import name [default])` | `Env.importSymbol` | The value bound to `name` in the polyglot bindings, or `default` if none is: `#f` if it isn't given (below, "Decided on review"). |
| `(polyglot-export name value)` | `Env.exportSymbol` | Binds `name` there, where the embedder's `context.getPolyglotBindings()` and other languages' imports see it. |
| `(java-type name)` | `Env.lookupHostSymbol` | A Java class (`"java.util.ArrayList"`), as a foreign value (below, "Permissions and the sandbox"): `foreign-new` instantiates it, `foreign-ref` reads its static fields, `foreign-invoke` calls its static methods. |
| `(foreign? obj)` | | Whether `obj` is a foreign value: neither a Scheme value nor converted to one at the boundary. |
| `(foreign-null? obj)` | `isNull` | Whether `obj` is a foreign null (Java's `null`, JavaScript's `null` and `undefined`). |
| `(foreign-ref obj key)` | `readArrayElement`, `readHashValue`, `readMember` | An array element for an exact integer key on an array; else a hash value on a hash; else a member for a string or symbol key. |
| `(foreign-set! obj key value)` | `writeArrayElement`, `writeHashEntry`, `writeMember` | The same, written. |
| `(foreign-length obj)` | `getArraySize`, `getHashSize` | An array's length, or a hash's number of entries. |
| `(foreign-keys obj)` | `getHashKeysIterator`, `getMembers` | A hash's keys, else an object's member names (strings), as a list. |
| `(foreign->list obj)`, `(foreign->vector obj)` | `readArrayElement`, `getIterator` | An array's elements, or an iterable's, as a new list or vector. |
| `(foreign-invoke obj member arg ...)` | `invokeMember` | Calls a method. |
| `(foreign-new constructor arg ...)` | `instantiate` | `new`, for a Java class or another language's constructor. |
| `(foreign-instance? obj type)` | `isMetaObject`, `isMetaInstance` | `instanceof`: whether `obj` is an instance of the meta object `type` (a Java class, another language's type). |

**Values.** D10's boundary applies in both directions, unchanged. What comes
in (a result, an element, a binding, a callback's argument) becomes the one
Scheme representation of it when there is one: interop's integers and big
integers are exact integers, floats flonums, strings fresh strings, booleans
booleans. So `string?` and `number?` are true of what another language
returns as a string or a number, and every string and arithmetic procedure
takes it. Everything else stays a foreign value, compared by identity. What
goes out is not converted: Scheme values are interop values (D10), so a
vector is an array to another language, a list an iterable, a procedure an
executable.

- **Foreign arrays, objects and hashes are not Scheme data.** R7RS §3.2's
  types are disjoint, and `pair?`, `vector?` and the other type predicates
  stay false for a foreign value. A Java array is not a vector, so
  `vector-ref` raises an error on it; its elements are read with
  `foreign-ref` or copied with `foreign->vector`. InteropLibrary's class
  documentation asks a target language to *"embed the interop protocol
  semantics as part of their existing language semantics"*, so that its
  array operations work on foreign arrays (GraalJS indexes a Java list with
  `[]`). Scheme has no member-access syntax to embed it in, and making
  `vector-ref` dispatch on foreign values would answer `vector?` in a way
  that `vector-fill!`, `vector-copy!` and the rest of §6.8 would then all
  have to keep. *Rejected* for now: the explicit accessors are what the
  Lisps on hosted runtimes (Clojure's interop forms) do.
- **Foreign executables are procedures.** `procedure?` is true of a foreign
  value that `isExecutable` answers, and every way Scheme calls a procedure
  calls it: a call, a tail call, `apply`, `map`, a `dynamic-wind` thunk, a
  handler. It is the one type predicate that answers for foreign values,
  because calling is the one operation R7RS's procedures have, and it is
  what GraalVM's languages do with each other's functions. A call whose
  callee is not a Scheme closure (until now the "not a procedure" error)
  makes the call through `InteropLibrary.execute`, with an inline cache of
  libraries of the site's own (below, "Foreign access in compiled code").
  The arguments go out unconverted and the result comes back
  converted; an `ArityException` or an `UnsupportedTypeException` is a
  Scheme error (D8).
- **Rule 1 (D5).** Foreign code may call Scheme back, so the interop calls
  are the runtime's (`Foreign`), not the builtins': the library's
  primitives check their arguments and call it, and rule 1's check
  (`//tests:rules`) still keeps `InteropLibrary` and call targets out of
  every builtin. Scheme that foreign code calls runs as a callback, under a
  root prompt of its own (below), so no capture ever includes a Java frame.

**Errors.**

- *"Interop messages throw checked exceptions to indicate error states. The
  target language is supposed to always catch those exceptions and
  translate them into guest language errors of the target language"*
  (InteropLibrary). Every `InteropException` of the procedures above (no
  such member, an index out of range, wrong argument types, not executable)
  is a Scheme error, which `guard` catches.
- **A foreign exception is raised in Scheme as itself.** An
  `AbstractTruffleException` that another language (or Java, through host
  interop) throws out of a foreign call is raised at the call site, as a
  primitive's error is (D8), with the exception object as the raised
  object: `guard` and `with-exception-handler` get the foreign exception, a
  foreign value. `error-object?` is true of it (R7RS §6.11: *"an
  implementation-defined set of objects"*), with its interop exception
  message (`getExceptionMessage`, else its display string) as
  `error-object-message` and no irritants; its members (a Java exception's
  methods) are reached with `foreign-invoke`. One that no handler takes
  leaves the Scheme root as that same exception, after the after-thunks it
  skips (D8), so the language or embedder that called Scheme gets its own
  exception back.
- **A Scheme error in another language** is D10's and D8's ("Errors as
  Truffle exceptions"): a `SchemeError`, an `AbstractTruffleException` that
  is the raised object to interop, with its message, location and stack
  trace, which the other language can catch. If it comes back into Scheme
  through the foreign frames uncaught, it is raised again at the foreign
  call's site as the object Scheme raised (`eq?` to it), so a `guard`
  around the foreign call catches what a callback inside it raised.
- Internal Java exceptions are still never converted (D8), and Truffle's
  exit and cancel exceptions pass through every frame untouched.

**Callbacks.** A Scheme procedure that foreign code calls (a callback) runs
as D10's embedder calls do, under a root prompt of its own
(`InteropCallRootNode`), so its tail calls, captures and stack spills stay
inside it. It runs in the dynamic environment of the foreign call (its
parameters and current ports, inside its `dynamic-wind` extents), but with
**no exception handlers**: a raise that nothing inside the callback handles
leaves it as a `SchemeError` (after the callback's own after-thunks), passes
through the foreign frames as an exception they can catch, and is raised
again at the foreign call's site, where the handlers outside are. Handing
the outer handlers to the callback would let `guard`'s handler try to abort
to a prompt beyond the foreign frames (D4), which no capture can reach. So a
`raise-continuable` whose only handler is outside can't continue the
callback: crossing a foreign frame unwinds it, as an exception crossing
another language does.

**Continuations across foreign frames.** No capture includes a foreign
frame: Java frames can't be captured (D5), and the callback's root prompt
delimits every capture inside it, so a continuation captured in a callback
ends at the foreign call. R7RS's `call/cc` would give one that includes the
foreign frames and the Scheme frames beyond them; we can't, so each case
that would need it is a Scheme error, raised where the continuation is
invoked (before any `dynamic-wind` thunk runs), that `guard` catches.
Espresso, GraalVM's Java, does the same for its continuations: `suspend`
fails with `IllegalContinuationStateException` when *"there is a non-java
frame on the stack"* (GraalVM's Espresso Continuations guide).

- The context counts the foreign calls on the stack (each of the procedures
  above that enters another language or Java, and each foreign call of a
  call site), and a continuation records the count when it is captured. It
  can be invoked only where the count is the same:
  - in a callback, a continuation captured outside the foreign call would
    **escape through the foreign frames**: an error;
  - after the foreign call has returned, a continuation captured in its
    callback would **resume frames that are gone**: an error.
  - With the same count, D10's rule holds: a continuation captured in one
    callback and invoked in a later one (of the same or another foreign
    call) runs the rest of the first, and the later callback returns what
    that rest returns, as continuations do between an embedder's calls (so
    a generator works when another language calls it).
- Escape-only continuations (`%call/ec`, M5-04) need no check: the escape
  analysis makes one only when `k` never reaches a procedure it can't see,
  so no foreign frame can sit between `k`'s call and its prompt.
- *Rejected:* unwinding through the foreign frames with a
  `ControlFlowException`, as a language unwinds its own frames. Truffle
  gives no contract for one crossing another language's frames (which may
  or may not run their `finally` blocks), and only escapes would work.
  Re-entering a callback's continuation after its foreign call has
  returned would need the foreign frames back.

**Stack depth across foreign frames.** A recursion through another
language (Scheme calls SL, which calls Scheme back, which calls SL, ...)
keeps every level on the Java stack: a callback's own frames can spill
(D10, "Stack-depth spill"), but the foreign frames below its prompt can't,
and so neither can the Scheme frames below them.

- *`sandbox.MaxStackFrames` counts the other language's frames already.*
  The limit is *"the maximum number of frames a context can push onto the
  stack"*, with *"a thread-local stack frame counter ... incremented on
  function enter and decremented on function return"* (the sandbox guide):
  the sandbox instrument counts the `RootTag` enters of every language in
  the context, so SL's frames count with Scheme's (those on the stack and
  those pending, D10). Measured: a Scheme→SL→Scheme recursion under a
  limit of 60 stops at 61 frames, 30 levels, with the limit's cancel.
  Java's frames (the host's, and the interop between languages) are not
  guest frames, and Truffle counts none; nor do we. Nothing to add.
- *Without a limit, the Java stack overflows, and that is a Scheme error.*
  Truffle turns a `StackOverflowError` that reaches the embedder into a
  `PolyglotException` whose `isResourceExhausted()` is true (*"if host
  runtime throws ... StackOverflowError, then they will be translated to
  a PolyglotException"*, its Javadoc): clean, but Scheme can't catch it.
  GraalVM's languages turn it into an error of their own where it is
  thrown (GraalJS's `RangeError: Maximum call stack size exceeded`,
  GraalPy's `RecursionError`, TruffleRuby's `SystemStackError`), as the
  Bytecode DSL's `interceptInternalException` describes: *"if a Java
  StackOverflowError is thrown, this hook can be used to return a
  guest-language equivalent exception that the guest code understands"*.
  Scheme alone never overflows (it spills), so an overflow comes from
  within a foreign operation: each one (`Foreign`) catches a
  `StackOverflowError` that leaves it and raises a Scheme error at its
  call site, which `guard` catches once the stack has unwound to it. An
  overflow while raising it (the stack is still nearly full there) leaves
  for the next foreign operation out, which does the same. Measured on the
  test executors' default stack, uncompiled, a Scheme→SL→Scheme recursion
  overflowed between 100 and 200 levels.

**Permissions and the sandbox.** The embedder decides, through the Env.

- `polyglot-eval` evaluates only languages that `Env.getPublicLanguages()`
  lists and `isPolyglotEvalAllowed` allows (`Context.Builder.allowPolyglotAccess`
  and the context's permitted languages); any other is a Scheme error that
  names it and the ones available. `parsePublic`'s Javadoc asks languages
  to *"check for eval permissions for each public language prior to calling
  this method"*.
- `polyglot-import` and `polyglot-export` need
  `isPolyglotBindingsAccessAllowed()` (*"Guest languages should hide or
  disable all polyglot bindings builtins if this flag is set to false"*):
  without it, they raise a Scheme error.
- `java-type` needs `isHostLookupAllowed()` (`allowHostClassLookup`, and
  its class filter), under every sandbox policy, and what Scheme may do
  with the class and its objects is the embedder's `HostAccess`. No policy
  restricts host class *lookup*. `SandboxPolicy`'s Javadoc asks, under
  `CONSTRAINED`, that *"host class loading must not be enabled"* and that
  the `HostAccess` not allow *"unrestricted public access"*: the default is
  `HostAccess.CONSTRAINED`, under which *"To expose a host class method, it
  has to be annotated with `@HostAccess.Export`"* (the sandbox guide).
  `ISOLATED` and `UNTRUSTED` only narrow the `HostAccess` further. GraalJS's
  `Java` object is likewise *"only available when host class lookup is
  allowed"*, whatever the policy (its JavaScriptCompatibility.md). So under
  `CONSTRAINED`, `java-type` reaches a class's `@HostAccess.Export` static
  methods, fields and constructors, and `foreign-instance?` works with any
  class the filter allows. (Until the review below, `java-type` refused
  under `CONSTRAINED` and stricter: a refusal of ours that the policies
  don't ask for.) The language itself declares `UNTRUSTED` (D10, M11-11):
  the library is gated by what the policies and the embedder restrict, the
  context's permitted languages, its polyglot access, its class filter and
  its `HostAccess`.
- **Under `ISOLATED` and `UNTRUSTED`** the language runs in the polyglot
  isolate (D10, "ISOLATED and UNTRUSTED"), whose library holds Scheme alone.
  So `polyglot-eval` reaches only Scheme there (`polyglot-language-available?`
  is true of `scheme` and of nothing else), and a context that permits
  another language with Scheme can't be built: Truffle refuses it (*"No
  native isolate library is available for the requested language(s)"*), as
  every language it permits must be in the isolate, and declared for the
  policy. That is inherent to an isolate library of one language: the
  engine spawns one isolate for the context, from one library that holds
  every language the context permits, and GraalVM's own isolate libraries
  are one language each (`js-isolate`, `python-isolate`, `wasm-isolate`;
  *"Support for more languages is planned"*, the embedding guide's
  "Polyglot Isolates"; mx's `register_polyglot_isolate_distributions`
  builds one per language). An isolate with other languages in it would
  need their jars in `//:scheme_isolate`'s build: new artifacts, not
  planned. `java-type` looks the class up in the host, through the
  isolate (below). Everything else works as on the JVM, through the
  isolate's handles: the polyglot
  bindings, the values the embedder hands Scheme (proxies, and Java objects
  as the policy's `HostAccess` allows: by default only members annotated
  `@HostAccess.Export`, and no list, array or map access, which `UNTRUSTED`
  forbids enabling, so a Java list is a foreign value with no elements),
  host functions called and calling Scheme back, a host exception raised in
  Scheme as itself, and the continuation checks (a continuation can't
  escape through the host's frames). Nothing in the library needed to
  change for the isolate.
  - *`java-type` in the isolate*, under any policy (`engine.SpawnIsolate`
    puts a `TRUSTED` context there too), is the host's lookup:
    `Env.lookupHostSymbol` goes through the isolate to the host's JVM,
    which has the class and its members, and the class is a handle to it,
    as a Java object handed in is. So it works as on the JVM, within the
    context's `HostAccess`: under `TRUSTED` with `HostAccess.ALL`, all of
    the class; under `ISOLATED` and `UNTRUSTED` (`HostAccess.ISOLATED` and
    `UNTRUSTED` by default), its exported members. No constant set when the
    isolate is built is needed to tell the isolate from the native
    launcher: the check below, for an image without reflection metadata,
    reads a class's members only when the class is an object of the image
    itself. Interop tells them apart: `InteropLibrary.asHostObject` throws
    `HeapIsolationException` *"if the guest object represents a host object
    located in a foreign heap, for example in a polyglot isolate"*.
- **The launchers.** The `scheme` launcher's context is the launcher
  framework's, `allowAllAccess(true)` (D17), as GraalVM's own launchers'
  are, so a script can use all of the library. What it reaches is what
  GraalVM's language standalones reach:
  - *The JVM launcher* (`bazel-bin/scheme`) has Java: `java-type` finds any
    class on its JVM. Its module path has Scheme alone, and another
    language's jars are added as GraalVM's thin launcher adds them in its
    JVM mode: `--vm.p=<path>` (or `--vm.-module-path=<path>`) is appended
    to the launcher's module path (launcher.cc, `VM_P_ARG_PREFIX`), where
    the embedding guide wants *"all polyglot and language JAR files"*;
    `--vm.cp=<path>` puts them on the class path, which Truffle searches
    too. GraalVM's JVM standalones fetch a language into their module path
    with `<launcher>-polyglot-get <language>` (TruffleRuby's polyglot guide,
    GraalPy's "Installing other dynamic languages"); we have no download
    command, and `--vm.p` takes the jars from wherever the user has them.
  - *The native launcher* (`bazel-bin/scheme-native`) is Scheme alone, as
    GraalVM's native standalones are: *"To use other GraalVM languages, you
    need the JVM Standalone. The Native Standalone does not support
    installing extra languages"* (TruffleRuby's polyglot guide), and
    GraalPy's Java interoperability *"require[s] a JVM-based GraalPy
    runtime"*. A native image has other languages only if they are built
    into it (the embedding guide, "Build Native Executables from Polyglot
    Applications"): new artifacts in the launcher's image, not planned.
    `polyglot-eval` of another language is the "not available" error there.
  - *Java in a native image* needs the classes' reflection metadata: *"For
    native launchers and native executables using Java as a Target
    Language and accessing classes other than Java arrays, it is required
    to recompile the image and provide a reflection configuration file"*
    (the Polyglot Programming guide), a `reachability-metadata.json` under
    `META-INF/native-image/` (the embedding guide, "Configuring Native
    Host Reflection"). The native launcher is built with none, so a class
    found there has no constructors, methods or fields. In a native image
    (`ImageInfo.inImageRuntimeCode()`), `java-type` checks for that: if the
    class is an object of the image itself and reflection sees no public
    constructor, method or field of it (host interop reads a class's
    members by reflection, so it would see none either), `java-type`
    raises an error that says the image has no reflection metadata for the
    class, rather than answer a class whose every use is then "not
    supported". An interface passes (one with no methods is legitimate,
    and `foreign-instance?` needs only the class). In an embedder's image
    built with metadata for the class, `java-type` works as on the JVM:
    `//tests:polyglot_native` builds the launcher's library with metadata
    for two classes, as an embedder's jar gives it, and runs `java-type`
    through it. (Until the review below, it refused in every native
    image.)

**Foreign access in compiled code.** Foreign values are reached as
InteropLibrary's documentation asks of a language: through libraries
cached in nodes of the site's own (`@CachedLibrary`, `ForeignNodes`), so
that compiled code sends the other language's own message for the value
the site has seen (an SL function's call, a Java field's read) and can
inline it, with no boundary between the two. Each cache holds up to 3
receivers, then the DSL's uncached version of the specialization takes
over, behind a boundary.

- *Calls.* `Call` and each cache of a trampoline (`Trampoline.TailCalls`,
  which also makes a prompt's calls: a callback's procedure, `apply`'s
  tail call) have a specialization for a callee that isn't a closure,
  `doForeign`, with a node of its own (`ForeignNodes.CallNode`) that caches
  the callee's library; a value that isn't executable is the "not a
  procedure" error, as before. Nothing else about the call changed: it
  counts as a foreign call on the stack (`Foreign.enter`), so continuations
  are checked as above, and its errors and exceptions are Scheme's as
  above. The result comes in through `ForeignNodes.IncomingNode`, which
  takes a `long`, `double`, `boolean` or `int`, and a foreign boolean or
  number that fits in a `long`, in compiled code, and leaves the rest
  (strings, big numbers, values with identity, such as Java objects and
  proxies, which keep it through a table, D10) to `InteropValues.toScheme`,
  behind its boundary.
- *The `foreign-*` procedures.* Each is a node of the runtime's
  (`ForeignNodes`: `ReadNode`, `WriteNode`, `LengthNode`, `InvokeNode`,
  `InstantiateNode`, `IsInstanceNode`, `IsNullNode`, `ElementsNode`), a
  child of the primitive's node, so a call site that runs the primitive in
  place ("Primitives run in place") has a cache of its own. Each caches the
  receiver's library (the type's, for `foreign-instance?`); `foreign-ref`
  and `foreign-set!` have one specialization for an array element (an exact
  integer key on a value with array elements) and one for a hash or a
  member. A symbol as a member name is a constant of its own cache
  (`MemberNameNode`: a symbol's name can't change), so the member's cache
  in the other language sees a constant name; a string's is read each time.
  `foreign-keys`, `foreign->list` and `foreign->vector` loop with a second,
  dispatched library for the iterator or the members' array. Each message
  that may run foreign code is a foreign operation, with its errors, as
  before; `foreign?` needs no interop. The `polyglot-*` procedures and
  `java-type`, which go through the Env, run once and stay behind their
  boundaries.
- *The interpreter's host compilation.* `doForeign` is an
  `@InliningCutoff`, in `Call` and in the trampoline, as `doDirect` and
  `doIndirect` are ("The interpreter's first runs", M10-02;
  `HostInliningCutoffTest`), so HotSpot's compilations of `continueAt` don't
  take it in. With `-Djdk.graal.Log=HostInliningPhase` and the
  interpreter: `fib`'s `continueAt` is the same graph as before (cost
  1,280), and the foreign benchmark's (below), whose sites call SL, 1,749
  to 2,259 over its compilations against 1,827 to 2,290, `doForeign` cut.
- *Tests.* `PolyglotTest` checks, in every mode, that a site's call node
  and a trampoline's each cache a library for SL's function
  (`foreignCallsUseTheSitesInteropCaches`, through `Introspection`), that
  each `foreign-ref` and `foreign-set!` in a loop over an SL object and
  Java's arrays, lists, maps and fields caches a library
  (`foreignAccessorsUseTheirInteropCaches`), and that loops of calls, tail
  calls, callbacks and every `foreign-*` procedure compile with no
  performance warning (`compiler.TracePerformanceWarnings=all`).
- *Measured* (`bench/polyglot/foreign.scm`, bench/README.md "Polyglot"):
  interleaved against `main` and `main` against a copy of itself (the A/A
  noise floor), 8 rounds in a rotating order, a fresh JVM each, the
  launcher's JVM options and `-Xmx2g`, an Apple M3 Max shared with other
  agents (1-minute load 4.2 to 6.5 at every run's start and end); the
  medians of the per-round ratios. With the JIT, the median of iterations
  21-30 of 1,000,000 calls each: a call of SL's `add` at a call site 22.5
  ms to 0.33 ms (0.015 times; A/A 1.002), and as a tail call 22.8 to 0.34
  (0.015; 1.003): compiled, the loop inlines SL's function. SL's loop of
  callbacks into Scheme, which this doesn't change, 1.005 (1.011). In the
  interpreter, the median of iterations 6-10 of 100,000: calls 0.63 times
  (A/A 1.025), tail calls 0.74 (1.011), callbacks 0.99 (0.98).
  - The `foreign-*` procedures as nodes, in the same runs (against the
    cached calls alone, and against `main`): `foreign-ref` of a Java
    `int[]`'s element 60 ms to 0.89 ms (0.015 times; against `main`, 82
    ms, 0.011; A/A 0.83), and of a Java object's field 118 ms to 0.44
    (0.004; against `main`, 34 ms, 0.013; A/A 1.00). The uncached reads
    were bimodal from one JVM to the next (`main`'s array reads 20 to 99
    ms by round, its field reads 33 to 84, and 33 to 129 after the cached
    calls; each case run alone, the field reads were 31-36 ms either way),
    an effect of the host's profile of the uncached library's code, which
    the nodes don't have. Calls and callbacks 1.00-1.01. In
    the interpreter, array reads 0.93 times (against `main` 0.89, A/A
    1.02) and field reads 0.32 (against `main` 0.56, A/A 0.89).
  - First iterations (JIT, the same runs, both changes against `main`):
    calls 0.91 times (A/A 1.10), tail calls 0.69 (1.05), array reads 0.92
    (1.04), field reads 0.71 (0.97), callbacks 1.00 (1.00).
  - Native: the native launcher has neither SL nor Java classes (above),
    so foreign values reach native code through an embedder, here a JVM
    that runs Scheme in the polyglot isolate (`ISOLATED`, the native
    `//:scheme_isolate`) and hands it a `ProxyExecutable`, a `ProxyArray`
    and a `ProxyObject` through the bindings. Each access crosses to the
    host's JVM, about 1 µs, so caching is a smaller share: 15 iterations of
    100,000 a run, the median of the last 5, 8 interleaved rounds against
    `main`'s isolate and a copy of it (load 3.7-9.8): calls 0.95 times (A/A
    0.99), tail calls 0.95 (1.00), array reads 0.93 (0.99), member reads
    0.94 (1.01); first iterations 0.94-0.97 (A/A 0.99-1.00).
  - Scheme alone, with both: `bench-check` all 25 within their thresholds
    (machine factor 1.03, adjusted ratios 0.97-1.07, load 4.7-5.7); and
    its measures interleaved with `main` (4 rounds, load 3.5-9.6), medians
    of the ratios: `cpstak` 1.03 (both sides 97 or 119-122 ms by run),
    `fibc` 0.96, `peval` 0.88 (0.61-1.60), `puzzle` 1.02, `takl` 1.01.

**Testing with a second language.** The tests need another Truffle language.
`org.graalvm.truffle:truffle-sl`, GraalVM's SimpleLanguage, is on Maven
Central at the Truffle version: one jar and ANTLR's runtime, where GraalJS
(`js-language`) brings its regex engine and ICU, tens of megabytes. SL has
functions that call foreign executables, objects with members, `eval` of
other languages and `import` of polyglot bindings, and its errors are
`AbstractTruffleException`s: enough to cross every boundary above. Java
objects (arrays, lists, maps, exceptions) cover the rest through host
interop. It is a **test-only** dependency (D11): pinned in
`maven_install.json` at `TRUFFLE_VERSION`, on the module path of
`PolyglotTest` alone, never in the language's module, the launcher or the
native image. `PolyglotTest.Isolated` runs the library in the polyglot
isolate under `ISOLATED`, `UNTRUSTED` and a `TRUSTED` isolate, with no
second language; like `SandboxTest.Isolated`, only when named
(`//tests:unit_isolate_PolyglotTest`), since the isolate is a native-image
build.

**Decided on review.** The maintainer approved D20 and #237 and asked for
their open questions to be resolved as GraalVM recommends. Each is
decided above, where it applies, with its source; in short:

- *The names stay.* They are the other languages' own, in Scheme's
  spelling: GraalJS's and TruffleRuby's `Polyglot.eval`, `evalFile` /
  `eval_file`, `import`, `export` and `Java.type`; GraalPy's
  `polyglot.eval`, `import_value`, `export_value` and `java.type`; and
  `foreign` for what GraalPy calls `polyglot.ForeignObject` and TruffleRuby
  `Truffle::Interop.foreign?`. For an unbound name, each language answers
  its "nothing": GraalJS *"If no language has exported a value identified
  by key, undefined is returned"* (JavaScriptCompatibility.md), GraalPy
  `None` (`PolyglotModuleBuiltins`), SL `null` (`SLImportBuiltin`), the Env
  itself `null` (*"Reading a symbol that does not exist will return
  null"*); TruffleRuby alone raises a `NameError`. Scheme has no null, and
  `#f` is its "not found" (`assoc`, `member`, `get-environment-variable`),
  so `polyglot-import` keeps answering `#f`, and takes an optional
  default to answer instead, as SRFI 69's `hash-table-ref/default` does:
  `(polyglot-import name unbound)`, with a fresh `unbound`, tells an
  exported `#f` from no binding.
- *The test-only dependency* (`truffle-sl`, the ANTLR runtime): approved
  with #237.
- *Continuations across foreign frames* stay as decided above. Truffle's
  contract for unwinding through another language's frames is the guest
  exception (`AbstractTruffleException`, which interop passes through and
  InteropLibrary asks languages to translate); a `ControlFlowException`
  has none (InteropLibrary's own try/catch sample runs its finally block
  for one, but nothing obliges another language to). The Bytecode DSL's
  continuations suspend a root's own frame, and Espresso's fail when
  *"there is a non-java frame on the stack"*.
- *The launchers*: the JVM launcher has Java, and other languages through
  `--vm.p`, as GraalVM's thin launcher takes them; the native launcher is
  Scheme alone, with Java only for classes it has reflection metadata for
  (none), as GraalVM's native standalones (above, "The launchers").
- *`java-type` under `CONSTRAINED`, `ISOLATED` and `UNTRUSTED`*: Truffle's
  checks (`isHostLookupAllowed`, the class filter, the `HostAccess`), and
  no refusal of ours (above).
- *Scheme alone in the isolate* is inherent to a one-language isolate
  library, as GraalVM's are (above).
- *`java-type` in a `TRUSTED` isolate* works: the lookup is the host's, so
  no constant set when the isolate is built is needed (above).
- *`java-type` in an embedder's native image* works where the image has
  the class's reflection metadata, and says so where it hasn't (above).
- *Stack accounting*: Truffle's `sandbox.MaxStackFrames` already counts
  the other languages' frames; a Java stack overflow through foreign
  frames is a Scheme error (above, "Stack depth across foreign frames").

### D21. SRFIs: every final SRFI, as `(srfi N)` libraries

The maintainer (2026-11-21): *"all the SRFIs that are confirmed (not the
draft ones)"* are in scope; *"it would be nice if we re-export or whatever
so e.g. `srfi-1` is also called `srfi lists` and stuff like that, your
call"*; and R7RS-large is not supported, only R7RS-small: no `(scheme
list)`-style library names, no `syntax-case`. Until now D10 kept SRFIs out.
docs/srfi.md surveys the 216 final SRFIs (the SRFI editors' srfi-data.scm
of 2026-11-17: 290 SRFIs, 216 final, 61 withdrawn, 13 draft) with each
one's class, names, group, sample implementation, tests and interactions;
this decision is what they follow.

| Class | | SRFIs |
|---|---:|---|
| Implement | 172 | docs/srfi.md (106 and 254 by the maintainer's calls below) |
| Implement, after the threads decision | 5 | 18, 21, 120, 216, 230, and 226's thread libraries |
| In R7RS-small: a re-exporting library (13), or syntax with no library (3); and 211, whose one library re-exports SRFI 139's syntax | 17 | 0, 6, 9, 11, 16, 23, 30, 34, 38, 39, 45, 46, 62, 87, 98, 211 (only `(srfi 211 syntax-parameter)`), 244 |
| Superseded by one we implement, provided anyway | 8 | 4, 25, 28, 47, 60, 69 re-export the later SRFI; 43 and 179 are incompatible with theirs (133, 231), so their own |
| Not applicable | 14 | 7, 10, 22, 70, 72, 88, 89, 90, 96, 97, 138, 203, 213, 261 |

**Scope.**

- *Final SRFIs only.* Withdrawn ones are out; a draft is surveyed when it
  is finalized, added to docs/srfi.md's table and classified as these were.
- *Opt-in, as D20's library is.* A program sees a SRFI only if it imports
  it: R7RS programs, the conformance suites and the interaction
  environment (which imports none, and takes `(import (srfi 1))`) are
  unchanged.
- *Names R7RS also has.* Where a SRFI's binding means what R7RS's does
  (SRFI 1's `map`, `member`, `assoc`; SRFI 133's `vector-map`), the library
  re-exports the standard binding, so importing both is one binding twice
  (D7). Where it means something else (SRFI 13's `string-map`, 5's `let`,
  17's `set!`, 61's `cond`, 219's `define`), the library has its own, and
  importing it with `(scheme base)` is R7RS §5.2's error unless the
  program uses `except` or `rename`, as the SRFI expects.
- *"It is an error"* in a SRFI is treated as in R7RS (D8, D9, D18): an
  error is raised where that is cheap, and a vendored test that expects a
  result there gets a row in its suite's Exceptions table, with the SRFI's
  text.
- *A vendored test the SRFI's text contradicts* gets a row too, with the
  text that gives the other result. The SRFI's document is what D21
  implements, and a test that disagrees with it is upstream's mistake (SRFI
  153's `oset4`, #419: its stop predicate ends the unfold an element before
  the result the test expects). The maintainer decides on each such row. A
  row must fail in every mode, so when upstream corrects the test the
  runner asks for the row's removal. *Rejected:* correcting our copy, by
  hand or by a patch `vendor-srfi` applies: the vendored tests stay
  upstream's bytes, and patches would need tooling for two tests.
- *R7RS-large stays out*: no `(scheme list)`, `(scheme comparator)`,
  `(scheme generator)`; a sample implementation that imports one is
  rewritten to import `(srfi 1)`, `(srfi 128)`, `(srfi 158)`. No
  `syntax-case`: SRFI 72 and 213, and 211's `syntax-case` sublibrary, are
  not applicable, and the sample implementations written with it (201,
  202, 226, 237, 239, 240, 241, 255, 265) are ported to `syntax-rules` or
  the expander, not vendored.

**Library names.** The canonical name is `(srfi N)`, as R7RS
implementations name them (chibi's `lib/srfi/1.sld`, Gauche's
`lib/srfi/1.scm`, STklos, Cyclone, Larceny's R7RS libraries). Each SRFI
library is one file and one instance; every other name below is rewritten
to the canonical one before the library is looked up (`Libraries`), so
`(srfi 1)` and `(srfi lists)` import the same cells, `cond-expand`'s
`(library ...)` sees every name, and an alias costs a table lookup:

- `(srfi N name)`, with N's mnemonic name: SRFI 97's names in R7RS's
  spelling, as Larceny's R7RS libraries have them (its
  `lib/SRFI/srfi/1.sld` defines `(srfi 1 lists)` and `(srfi 1)`).
- `(srfi :N)` and `(srfi :N name)`: SRFI 97's own form, which R6RS
  implementations use (Sagittarius's `sitelib/srfi/%3a1.scm` and
  `%3a1/lists.scm`, chez-srfi's `%3a1.sls`, Larceny's R6RS libraries); `:1`
  is an R7RS identifier. For N below 261 only, as SRFI 261 reserves it.
- `(srfi srfi-N)` and `(srfi name-N)`: SRFI 261's portable forms (the
  first is Guile's `(srfi srfi-1)`).
- `(srfi name)`: the maintainer's readable form, for a name exactly one
  final SRFI has. Nine names are shared (`records` by six SRFIs, `strings`
  by 13, 140 and 152, ...; docs/srfi.md lists them): those have no bare
  alias, and importing one is a syntax error that names the candidates
  (`(srfi 13 strings)`, ...), not "library not found".

The mnemonic names are the union of SRFI 97's table, SRFI 261's (which
renames two: 60's `integer-bits` is also `integers-bits`, 95's
`sorting-and-merging` also `sort-and-merging`) and srfi-data.scm's
`library-name` (for 207, 219, 265, 278), less SRFI 261's erratum that
gives 237 the name `combinators`, which is 235's. A SRFI's sublibraries
keep the names it gives them (`(srfi 160 u8)`, `(srfi 146 hash)`, `(srfi
166 base)`, `(srfi 41 primitive)`, 226's R7RS names `(srfi 226 prompt)`,
...); none is also its SRFI's mnemonic name, which the infrastructure's
test checks.

- *Feature identifiers.* `features` gains no `srfi-N` for a library: R7RS's
  `(library (srfi N))` requirement is the test for one, and a feature
  identifier would claim its bindings without an import. A reader-syntax
  SRFI we adopt, which has no library to test for, adds its `srfi-N`.
- *Rejected:* an `.sld` file per alias. R7RS has no "export everything
  imported", so each would repeat the SRFI's export list (SRFI 1's is about
  150 names), and be a library of its own to expand and instantiate (D7).
  *Rejected:* giving a shared bare name to one SRFI (`(srfi strings)` as
  152): the choice would be ours, not the SRFIs', and could not be taken
  back. *Rejected:* `(srfi N)` alone, as chibi has it: the maintainer asked
  for readable names, and the rewrite makes them free.

**Where they live, and when they load.**

- *A project of their own*, `src/srfi/`: the libraries as resources of the
  `scheme` module, named as `Libraries` names the prelude's (`(srfi 1)` is
  `srfi.1.sld`, `(srfi 160 u8)` is `srfi.160.u8.sld`), each SRFI's included
  code in a directory of its own. Not in `src/prelude/`: the prelude image
  is built from that project (D13), so every edit to a SRFI would rebuild
  the image and everything after it. `Libraries.locate` looks there after
  the prelude's resources and before the library path.
- *Ported code* keeps its upstream file header and licence notice and says
  what changed; the SRFI process's MIT-style licence allows it (the SRFI
  FAQ). Java primitives are `%`-names of `(r7rs %primitives)`, renamed on
  export as D20's are, so the interaction environment lists none of them,
  in a builtins file per group; AGENTS.md's areas gain a row per group,
  each owning its files.
- *Lazily, on first import*, expanded from source as `(graalvm polyglot)`
  is: a context pays nothing for a SRFI it doesn't import. Not in the
  prelude image: a context restores and runs every library body the image
  holds when it starts (D13), so 200 libraries there would cost every
  context. The infrastructure task measures the import of a large one
  (SRFI 1's sample implementation) on the JVM and native; if it matters, the
  image holds SRFI libraries dormant (expanded and serialized, restored on
  first import, a new `PreludeImage.FORMAT`), decided then with the
  numbers. The native launcher's image includes the resources.

**The infrastructure's choices** (M15-01):

- *The name table* is a data file of the project, `src/srfi/scheme/srfi/names.scm`:
  a datum per final SRFI, `(N class name ... ["reason"])`, with docs/srfi.md's
  class (`a`, `b`, `c`, `d`, or `threads` for "a, after threads") and its
  mnemonic names; the reason, for a SRFI that has no `(srfi N)` library
  (class d, R7RS's syntax 0, 30 and 62, 211 but its `syntax-parameter`), is what
  importing it says. `Libraries` reads it the first time a library name
  starts with `srfi`, so a context that names no SRFI reads nothing of the
  project. A lint test checks it against docs/srfi.md's survey (numbers,
  classes, names, the ² of a shared name). Not a Java table: the lint test
  and the groups read the same file, and it is no source of the compiler.
- *Where a name is rewritten*: wherever a library is named, an import, a
  program's `define-library` and `cond-expand`'s `(library ...)`, so a
  program's own `(define-library (srfi lists) ...)` is `(srfi 1)`. A name
  the table doesn't rewrite (`(srfi 280)`, a sublibrary) is looked up as
  written: the program's libraries, the prelude's resources, the project's,
  the library path.
- *Errors.* Only when none of those has the library does a `(srfi ...)` name
  get its own error rather than "library not found": a shared name lists its
  candidates; a class d SRFI is not applicable, with its reason; a threads
  SRFI waits for threads; a number that is no final SRFI says so; a final
  SRFI without a library says it is not provided yet. So a library of the
  program's or the library path's own under such a name still loads.
- *Primitives' names and files.* A SRFI's Java primitive is
  `%srfi-<N>-<name>` (`%srfi-14-char-set-contains?`), renamed on export to
  `<name>`, the name its messages give, arity errors and type errors alike
  (D8, "Messages"), or to `%<name>` for the library's own code to call; a
  group's primitives are in `src/builtins/scheme/builtins/Srfi<Group>Primitives.java`,
  named after docs/srfi.md's group codes (`SrfiListPrimitives`,
  `SrfiSynPrimitives`, ...), and `Builtins` refuses to start if one
  registers a name of another form. In the builtins project, not
  `src/srfi/`: it already runs the Truffle DSL processor, rule 1's check
  reads its sources, and `Builtins` lists each group's file once, so no
  group edits it. A SRFI's Java is a primitive as an area's is, so editing
  it rebuilds the prelude image, which records every primitive's name; its
  Scheme doesn't.

**Testing.**

- *Each SRFI's own tests, vendored read-only* under `tests/srfi/<N>/`, as
  `tests/r7rs/` is (AGENTS.md "Never"): from the SRFI's repository at a
  pinned commit, or chibi-scheme 0.12's `lib/srfi/<N>/test.sld` (BSD-3)
  where the repository has none, with a provenance header and the licence,
  by a `bazel run //:r7rs -- vendor-srfi <N>` that also runs them under
  chibi where chibi has the SRFI, to check the copy. They use `(srfi 64)`,
  `(srfi 78)`, `(chibi test)` (whose shim exists) or their own checks, so
  64 and 78 come first. Each runs in the four modes the conformance
  sections run in (interpreted, compiled, both tortures), and the
  conformance report gains a line per SRFI.
- *Differential tests* (`tests/diff/srfi-<N>-*.scm`) for the SRFIs chibi
  0.12 has (docs/srfi.md's column), and the fuzzer where a SRFI's
  procedures fit its generators; chibi's behaviour is a reference, not the
  spec (D19).
- *Unit tests* (`tests/scheme/test/`) for the names' resolution and each
  Java primitive; rule 1's check (`//tests:rules`) covers the new builtins;
  space cases (`tests/space/`) for the SRFIs that promise constant space
  (41, 127, 158, 171); deep-structure cases (rule 4) for any Java walker.

**How the tests run** (M15-03):

- *Ours beside the vendored ones.* A SRFI with nothing to vendor has its
  tests in `tests/srfi-ours/<N>/`, which isn't read-only, with a
  `tests.tsv` that names each test file, its kind and its number of tests.
  A vendored SRFI may have one too, for what `vendored.tsv` can't say: a
  file's number of tests where chibi gave none, or a driver of ours for a
  file no kind runs. Not inside `tests/srfi/<N>/`: `vendor-srfi` replaces
  that directory whole, and AGENTS.md's "Never" stays one rule for the
  whole of `tests/srfi/`. Each directory, either tree, is a SRFI's
  `//tests:srfi_<N>` and its three other modes' targets, found by a glob,
  so adding one edits no BUILD file.
- *A file runs by its kind* (tests/srfi/README.md): an `r7rs-program` as it
  is; a `chibi-test` through a driver program of ours that imports `(srfi N
  test)` and calls `run-tests`, with the library path finding the file as
  that library and tests/lib's shims giving `(chibi test)` and `(chibi)`;
  an `r6rs-program` through a driver of ours that reads the file as data,
  with a `#!` directive line (`#!r6rs`) taken as the comment R6RS makes it,
  rewrites its `import`'s `(rnrs ...)` to tests/lib's `(tests rnrs)` (R7RS's
  bindings and R6RS's `assert`, growing as tests need) and drops R6RS
  version references (`(srfi :1 (1))`), and `eval`s the body as one
  `(let () ...)` body in the environment of those import sets: R6RS §8.1
  makes a top-level program's body a `lambda` body, which D14 lets mix
  definitions and expressions. The vendored file is never edited, and
  being a program, the driver runs the same in every mode and through the
  native launcher. Each run gets a fresh working directory that links the
  test directories' files, as chibi runs them from the top of theirs:
  chibi resolves a program's `include` against the working directory, ours
  against the including file's, and both find the file there.
  *Rejected:* a reader that takes `#!r6rs` and an expander with R6RS's
  library versions: that is R6RS support, which D21 doesn't take on, in
  files no group owns. *Rejected:* each runner writing a rewritten copy of
  the file: the Bazel targets' Java driver, the native test and `bazel run
  //:r7rs -- test --srfi` would each carry the rewrite; one Scheme driver
  serves them all.
- *A vendored file run in parts.* A test that, compiled at once, takes
  longer than ConformanceRunner's 120 s a file (most of it Graal
  compiling, and recompiling, what one context calls) runs as part
  programs of ours, each in a fresh context, each compiling only what its
  share calls. A `parts` row of the SRFI's `tests.tsv` names the vendored
  file and its parts, so no runner runs it whole, whatever its kind; the
  parts' `file` rows count its tests, and must add up to its own where
  `tests.tsv` or chibi counts it. A part reads the file as data and
  evaluates its share in the interaction environment, where `import` is a
  form like the others, through tests/lib's `(tests parts)`: every form
  that isn't a unit (a test group, say), and the units its parts table
  gives it, refusing to run unless the table names each unit of the file
  once. A test whose groups are made as it runs (a loop's, one a step)
  can't be split into forms: its parts select groups by their path, the
  names of the groups around them, with `test-group` defined again in the
  interaction environment to run a group only if it is on one of the
  part's paths, within one or around one. Each part refuses to run unless
  each of the file's top-level groups begins some path, and fails if one
  of its paths named no group that ran; the parts' counts, adding up to
  the file's, check that each group ran once (M15-23: SRFI 250's stress
  tests, 22 million checks, most of them in one top-level group).
- *Counting.* A file's tests are counted from its output: the `(chibi
  test)` shim's `@@r7rs-test` lines (tests/lib), SRFI 64's simple runner's
  summary (`# of expected passes ...`) with its `FAIL` and `XPASS` lines,
  SRFI 78's `check-report` line (`*** checks *** : C correct, F failed`),
  the summary of Larceny's test library, which a SRFI's test may copy, as
  SRFI 128's R6RS program does (`N tests passed`, `F of N tests failed.`,
  each failing test's expression written after `Expression:`), else the
  exit status: one test, which passes when the program ends
  normally or exits with 0. A file must give its number of tests: its
  `tests.tsv` row's, else the number chibi ran (`vendored.tsv`'s `chibi`
  row: the differential comparison with chibi's counts), else one. A test
  run that ends early (an error, a timeout, a summary missing) fails.
- *A SRFI passes* when every test of its files passes but the rows of
  tests/srfi/README.md's Exceptions table for it, a test as the runner
  names it (the shim's label, SRFI 64's test name, the expression
  Larceny's report writes, the file for one counted by exit status), which must fail, in each mode and through the
  native launcher. docs/srfi.md's generated block has a row per SRFI with
  tests (its files, its tests, those passing in every mode and the
  exceptions), from the same counts and table, rewritten by `bazel run
  //:r7rs -- status` and checked by `bazel test //...` as plan.md's status
  block is.

**Hash tables** (M15-22: SRFI 125, and 69 over it; M15-23: 126 and 250 on
the same value):

- *One Java value for every table*, `SHashTable` among the runtime's
  values: a disjoint type, printed `#<hash-table>`, an opaque value to
  interop (meta object `hash-table`), whatever its equivalence. Its entries
  are in arrays in the order they were added (key, value, the key's hash),
  with an index of open addressing over them, as CPython's dictionaries
  have been since 3.6. So a table's order, which SRFI 125 leaves
  unspecified, is the order its keys were added in, less those deleted,
  the same in every run whatever the hashes (identity hash codes differ
  from run to run, and `(hash-salt)` is fixed, M15-21). A deletion leaves
  a hole, which the next resize compacts.
- *Built-in equivalences: Java alone.* A table over `eq?`, `eqv?`,
  `equal?`, `string=?` or `string-ci=?`, given as a procedure or as a
  comparator's equality predicate (SRFI 128's `eq-comparator`,
  `string-ci-comparator`, ...), or over `symbol=?` (as `eq?`: symbols are
  interned), hashes and probes in a primitive that calls nothing. A hash
  function given with one of them is kept for `hash-table-hash-function`
  and never called: any hash function consistent with the equivalence makes
  the same table, and SRFI 125 lets a table call it "zero, one, or more
  times". The hashes: `eq?`'s and `eqv?`'s, of a value they compare by
  identity, its identity hash code (`System.identityHashCode`), which a
  collection never changes, so nothing is rehashed when the collector moves
  a key (SRFI 125's "addresses as hashes", without its rehashing), and of
  the numbers, characters and booleans D1's `eq?` compares by value, by
  value. `equal?`'s is `default-hash`'s walk (M15-21: an explicit stack, a
  budget of nodes, so it ends on circular structure), except that a value
  `equal?` compares with `eqv?` (a record, a procedure, ...) hashes by
  identity, not to `default-hash`'s one constant. `string=?`'s and
  `string-ci=?`'s are `string-hash` and `string-ci-hash`.
- *Any other equivalence: Scheme calls, Java stores* (rule 1). A table
  whose equality predicate is another procedure (`=`, the default
  comparator's, a program's) keeps its entries in the same arrays. (srfi
  125)'s Scheme calls the comparator's type test and the hash function, a
  primitive lists the keys stored under that hash, Scheme calls the
  equality predicate on them, and a primitive reads, sets or deletes the
  entry of the key it found (found by `eq?`, which D1 makes hold for a
  fixnum read anew). What needs no equality is Java for both kinds: size,
  copies, keys, values, `hash-table-pop!`, `hash-table-clear!`.
- *The procedures that take procedures are Scheme*
  (`hash-table-update!`, `-intern!`, `-fold`, `-for-each`, `-map!`,
  `-prune!`, `-find`, `-count`, the set operations, ...): a walk is over a
  snapshot, a fresh vector of the entries that a primitive copies, so a
  procedure that mutates the table it walks (an error, SRFI 125) can't
  break the walk, and a continuation captured in a walk and resumed (twice,
  under torture) walks the rest of the same snapshot.
- *Immutable tables*, as SRFI 125 and R6RS have them: `hash-table` and
  `hash-table-copy` without a true second argument make one, and a mutator
  raises an error on it. SRFI 69 has no immutable tables, so (srfi 69)
  has its own `hash-table-copy` (a mutable copy), and its own
  `make-hash-table` and `alist->hash-table`, whose equivalence defaults to
  `equal?`; its other names are (srfi 125)'s.
- *`make-hash-table`'s other arguments* (SRFI 125: "implementation-
  dependent"): a non-negative exact integer is the initial capacity;
  `thread-safe` holds, a context running one thread (until M16);
  `weak-keys` and `weak-values` make a weak table, as SRFI 126's
  `weak-key`, `weak-value` and `weak-key-and-value` do, and
  `ephemeral-keys` and `ephemeral-values` raise 126's error for an
  ephemeral table (M15-23, below), rather than making a strong table
  (AGENTS.md's usability rule). Any other argument
  means nothing and is accepted: SRFI 125's own test passes
  `'random-argument`, `"ignored3"` and a vector, and expects a table.
- *Rejected:* a table with a user's equivalence as Scheme over vectors
  (plan.md's first idea for M15-22): two representations, so `hash-table?`
  and every procedure on both, and the arrays written twice, where keeping
  them in Java costs such a table a primitive call or two per operation,
  beside its calls of the user's procedures. *Rejected:*
  `java.util.HashMap` with a wrapper per key: an allocation per lookup, an
  order that follows the hashes, and no place for Scheme to compare keys.
  *Rejected:* a table over the default comparator as a built-in one: its
  equality is Scheme's (numbers by `=`, the values of registered
  comparators by theirs), so it is a table with a user's equivalence.
- *SRFI 126 (M15-23): the same tables, under R6RS's names.* `hashtable?`
  holds for every table, whichever library made it: a 126 table is a 125
  table and a 250 one. (srfi 126)'s procedures are (srfi 125)'s wherever
  they mean the same, with 126's arguments and results where they differ:
  `hashtable-ref` without a default is an error on a missing key,
  `hashtable-update!` returns the new value, `hashtable-keys`, `-values`
  and `-entries` give vectors, `hashtable-lookup` and `hashtable-find` a
  flag for whether they found one, and `hashtable-pop!` takes the first
  entry, as 125's does. `make-eq-hashtable` and `make-eqv-hashtable`, and
  `make-hashtable` given `#f` and `eq?` or `eqv?`, make tables whose
  `hashtable-hash-function` is `#f`, as 126 asks; a 125 table made without
  a hash function gives the one that goes with its equivalence (`#f` for
  `eq?` and `eqv?`). A pair of hash functions is kept as its car, which 126
  allows (an implementation "may return a single procedure even when a
  pair of procedures was passed"). `equal-hash` is `equal?`'s hash above
  (125's, a record by identity), and `string-hash`, `string-ci-hash`,
  `symbol-hash` and `hash-salt` are (srfi 128)'s, so a program that
  imports 126 with 125 or 128 imports each of them once (D7). No external
  representation (`#hash(...)`, `#hasheq(...)`) and no `quasiquote` of
  tables: 126 makes both optional, and a library adds no reader syntax.
- *Weak tables (126's `weakness`; 125's `weak-keys` and `weak-values`).*
  `weak-key`, `weak-value` and `weak-key-and-value` take effect. The table
  holds a weak key or value as a `java.lang.ref.WeakReference` in its
  arrays, in place of the object, registered with a `ReferenceQueue` of the
  table's own; each operation on the table first takes what its queue
  holds, and deletes the entries whose key or value was collected, so such
  an entry leaves the table's size, walks and order, as 126 asks
  ("associations in the hashtable which have the object as their key or
  value are deleted"). The entry's hash stays in its array, so the index
  finds the entry without its key. A boolean, character, number, symbol,
  the empty list or another constant is held strongly even in a weak
  table, as 126 recommends: a fixnum or a flonum is a Java box that `eqv?`
  makes again whenever it likes, and a weak reference would lose it at
  once. *Rejected:* `java.util.WeakHashMap`, which compares keys with
  `equals` (not `eq?`, `eqv?` or a program's equality), keeps no order,
  and would be a second representation, the one rejected above.
- *Ephemeral tables: an error.* `ephemeral-key`, `ephemeral-value` and
  `ephemeral-key-and-value` (and 125's `ephemeral-keys` and
  `ephemeral-values`) raise an error that says the JVM has no ephemerons
  and names the weak weakness to use instead. Java and Truffle have no
  ephemerons, and a weak table standing in for one never deletes an entry
  whose value refers to its key, the one case ephemerons are for: 126 lets
  a weak table be an ephemeral one, not the reverse. 126 makes every
  weakness optional and asks to "signal the user ... when an unsupported
  value is used", as the usability rule does. `hashtable-weakness` gives
  `#f`, `weak-key`, `weak-value` or `weak-key-and-value`; the `weakness`
  syntax checks its symbol when it expands, ephemeral ones included.
- *SRFI 250 (M15-23): the same tables, insertion-ordered already.* 250
  leaves it to an implementation whether 125's and 126's tables are its
  own, if they are insertion-ordered, and ours are. So (srfi 250)
  re-exports 125's binding for each procedure that means the same in both
  (`hash-table?`, `hash-table-ref`, `-set!`, `-delete!`, `-update!`,
  `-find`, `-count`, `-copy`, the set operations, ...), and has its own
  where 250 differs: `make-hash-table`, `hash-table`, `hash-table-unfold`
  and `alist->hash-table` take a comparator only, `hash-table` makes a
  mutable table, and `alist->hash-table` adds the entries in the reverse
  of the list's order, an earlier one taking precedence; `hash-table-add!`
  and `-replace!` are errors on a key present or absent;
  `hash-table-intern!` is an error on an immutable table even when the key
  is there; `hash-table-pop!` takes the last entry; `hash-table-keys`,
  `-values` and `-entries` give vectors, and `hash-table->alist` is in
  reverse order; `hash-table-map` takes no comparator, `hash-table-map!`
  returns the table and `hash-table-prune!` the number it deleted; and
  `hash-table=`, `hash-table-comparator`, `-fold-left`, `-fold-right` and
  the cursors are 250's alone. A program that imports 250 with 125
  excepts or renames the names they define differently (R7RS §5.2), as
  with R7RS's names above. `hash-table-comparator` makes a comparator of
  the table's equality, its hash function (or, for a table made without
  one, the hash that goes with its equivalence) and its type test where
  Scheme calls one.
- *250's cursors are positions.* A cursor is an entry's position in the
  table's arrays, a fixnum, and -1 is the end: the next and the previous
  cursor are the nearest live entries (a deletion leaves a hole), so a
  walk allocates nothing. A position holds until the arrays are rebuilt,
  when the table grows or is cleared, which 250's own limit on a cursor
  (no association "created, deleted, or moved" since) rules out already.
- *The runtime's part* (M15-23): `SHashTable` gains the weakness, the
  positions and the last entry, beside its arrays (plan.md's M15-23 names
  it).

**Random sources** (M15-35: SRFI 27, and 194's generators over it):

- *A record of (srfi 27)'s own, over a state Java steps.* A random source
  is a record type the library defines, so `random-source?` holds for
  nothing else (SRFI 27: "distinct from all other types of objects"); it
  prints as records do, `#<record random-source>`, is `equal?` only to
  itself, and is an opaque record to interop: no new runtime value, printer
  case or native-image class. It holds its state, a fresh vector of six
  fixnums (`long[]` storage) never handed out: MRG32k3a's x10, x11, x12,
  x20, x21 and x22. Java primitives (SrfiNumPrimitives,
  `%srfi-27-mrg32k3a-...`) make one from six integers and step it: the next
  integer below a range of up to m1 (2^32 - 209) by the rejection method,
  and the next real, (x + 1)/(m1 + 1) as a flonum, in `long` arithmetic,
  as the Scheme-only sample (`mrg32k3a-a.scm`) computes them, so the values
  are the sample's. The rest is the sample's Scheme (`mrg32k3a.scm`):
  ranges past m1 and reals finer than 1/(m1 + 1) from several draws, the
  state's external form, a list `(lecuyer-mrg32k3a x10 x11 x12 x20 x21
  x22)` that `write` and `read` carry, and `random-source-pseudo-randomize!`'s
  matrix powers. *Rejected:* a value type of the runtime's, as SRFI 125's
  tables are: it would change the runtime, the printer and `equal?` for an
  object that has nothing to show but its identity.
- *Continuations.* A source is a heap object, as a vector is: a
  continuation captured between two draws and resumed draws the source's
  next value, not again the one drawn after the capture, and the frames
  copied on a resume (rule 3) hold the same source. Drawing the same values
  again is what `random-source-state-ref` and `random-source-state-set!` are
  for.
- *Per context.* `default-random-source` is a definition of (srfi 27),
  whose body runs in each context that imports it ("Where they live, and
  when they load"), so no two contexts share one, and each starts in the
  sample's initial state, as every `(make-random-source)` does: a program
  that doesn't randomize draws the same values in every run.
- *Entropy.* `random-source-randomize!` gives the source a new state, each
  of its six numbers uniform below its modulus and neither triple all
  zeros, drawn from a `java.security.SecureRandom` made at the call: the
  operating system's entropy source. Not through `TruffleLanguage.Env`,
  which has no source of entropy: like the clock `current-jiffy` reads, it
  is no file or stream a program names, so D10's I/O rule doesn't reach
  it, and a context denied I/O can still randomize. Made at the call, never
  kept in a static field: the builtins are initialized when the native
  image is built (D17), and a generator made then would be seeded then, the
  same in every run (native-image refuses a `SecureRandom` in the image
  heap). *Rejected:* the sample's 16-bit generator seeded from the clock,
  which SRFI 27 calls "good enough for most applications with the notable
  exception of security related programs", and which randomizes two runs
  started in the same tick alike; reading `/dev/urandom` as a
  `TruffleFile`, which fails in a context without file access and on
  Windows.
- *An exact unit.* SRFI 27 makes `(random-source-make-reals s unit)`'s
  numbers "of the same numerical type as unit": an exact unit gives exact
  rationals, where the sample gives flonums for every unit.

**Boxes** (M15-52: SRFI 111 with 195; 161, 189 and 222 beside them):

- *One Java value for both SRFIs' boxes*, `SBox` among the runtime's
  values: a disjoint type, printed `#<box>`, an opaque value to interop
  (meta object `box`). Not D2's `Box`, the storage of a `set!` variable,
  which no program sees: that one carries the compiler's unboxed fixnum
  (`BoxRef`, `BoxSet`), and a value with a predicate, a printer case and a
  meta object is another class. SRFI 195: "In a Scheme system supporting
  both SRFI 111 and this SRFI, the bindings that are exported by both SRFIs
  have to be the same." So `(srfi 111)` and `(srfi 195)` export the same
  four primitives, `box`, `box?`, `unbox` and `set-box!`
  (`%srfi-111-box`, ...), and importing both is one binding twice (D7);
  `(srfi 195)` adds `box-arity`, `unbox-value` and `set-box-value!`
  (`%srfi-195-...`). A box keeps the number of values it was made with:
  one in a field, which `unbox` returns as it is, or zero or several in an
  array, which `unbox` returns as `values` does (D1's `MultipleValues`, a
  fresh one each time, so nothing a caller holds is the box's array). Each
  procedure is a primitive that calls nothing (rule 1) and runs in place at
  its call site (M5-09); only `box`, and `unbox` of other than one value,
  allocate.
- *Errors.* A box's number of values is fixed: `set-box!` with another
  number raises an error (SRFI 195: "It is an error if `set-box!` is called
  with a number of values that differs from the number of values in the box
  being set. (In other words, `set-box!` does not allocate memory.)"), as
  do `unbox-value` and `set-box-value!` with an index that is not an exact
  integer below it. No autoboxing, SRFI 111's optional section: `unbox` and
  `set-box!` of a value that is no box raise an error, rather than return
  the value or box it.
- *`equal?` is `eqv?`*, as for records. Both SRFIs make boxes' equivalence
  "the same as if they were implemented with records", and leave `equal?`
  on two boxes that aren't `eqv?` "implementation-dependent"; D9's `equal?`
  compares records by identity. So `equal?`'s walk, SRFI 128's
  `default-hash` (one hash for every such value) and SRFI 125's `equal?`
  tables (by identity) need nothing new. chibi-scheme's boxes are records,
  which its `equal?` compares field by field, so its `(equal? (box 1) (box
  1))` is `#t`: the differential test doesn't compare it.
- *Printed without their contents*, as tables are. SRFI 111 declines
  Racket's and Chez's `#&datum` ("this SRFI does not") and no reader task
  (M15-71, M15-72) adopts it, so a `#&1` that `write` gave could not be
  read back; and a box may hold itself, which `write`'s datum labels, for
  pairs and vectors, would have to cover.
- *Continuations.* A box is a heap object, as a vector is: the frames
  copied on a resume (rule 3) hold the same box, so a `set-box!` after a
  capture is seen by every resumption.
- *SRFI 161, 189 and 222* are their samples' Scheme over records of their
  own: 161's unifiable boxes, 189's Justs, Lefts and Rights (which keep
  their values in a list, as the sample does: SRFI 195 calls its boxes "the
  natural candidate" for them, but a Just is no box to `box?`), 222's
  compound objects. No Java.
- *Rejected:* SRFI 195's sample, a record over a list of the values: its
  `unbox` applies `values` to the list and its `set-box!` allocates a new
  one, where SRFI 195 says `set-box!` "does not allocate memory", and its
  boxes would print as records. *Rejected:* SRFI 111's sample, a record of
  one value, beside 195's: the two SRFIs' bindings must be the same.

**Homogeneous numeric vectors** (M15-37: SRFI 160, and 4 over it; 66, 74,
178, 207, 231, 63, 47, 274 and M15-72's reader build on them):

- *A `u8vector` is a bytevector*, `SBytevector`, as SRFI 160 asks of an
  R7RS system ("should use the same datatype for bytevectors and for
  u8vectors"), printed `#u8(...)` as it is already. `(srfi 160 u8)`
  re-exports R7RS's procedures where they mean the same (`make-u8vector`
  is `make-bytevector`, `u8vector-ref` is `bytevector-u8-ref`, and
  `u8vector`, `u8vector?`, `-length`, `-set!`, `-copy`, `-copy!`,
  `-append`), so importing it with `(scheme base)` is one binding of each
  (D7), and the rest are 160's over bytevectors.
- *One Java value for the other eleven*, `SNumericVector` among the
  runtime's values: a type tag and a Java primitive array, one class for
  every type, so the printer, `equal?`, interop and the allocation reporter
  have one case each. The types are disjoint from each other and from
  every other type (SRFI 160): `vector?` and `bytevector?` are false of
  them.

  | Type | Storage | An element is |
  |---|---|---|
  | `s8`, `s16`, `s32`, `s64` | `byte[]`, `short[]`, `int[]`, `long[]` | a fixnum |
  | `u16`, `u32` | `char[]`, `int[]` (read as unsigned) | a fixnum |
  | `u64` | `long[]` (read as unsigned) | a fixnum, a bignum from 2^63 |
  | `f32`, `f64` | `float[]`, `double[]` | a flonum (an `f32`'s float's value, exactly) |
  | `c64`, `c128` | `float[]`, `double[]`, two per element | a non-real complex number with flonum parts, `1.0+0.0i` for a real part alone, as chibi gives it |

- *Valid elements only.* SRFI 160 (and 4): "It is an error to try to use a
  constructor or mutator to set an element to an invalid value", an
  integer vector's being an exact integer in its range, a float vector's
  an inexact real, a complex vector's an inexact number. The check is a
  compare or two, so a constructor, a mutator, `vector->@vector`,
  `list->@vector` and interop's writes raise an error on an invalid value,
  never clamping, wrapping or converting it (above, "*It is an error*"):
  `(s8vector 200)`, `(u64vector -1)` and `(f64vector 1)` are errors, the
  last where chibi converts 1 to 1.0. An `f32` (and a `c64`'s part) takes
  any flonum and rounds it to the nearest float, a float's conversion,
  so 1e40 becomes `+inf.0`, as chibi does. `make-@vector` without a fill
  fills with zeros.
- *Mutable, a literal immutable.* The value carries an immutability flag,
  as `SBytevector` does, for M15-72's literals; a mutator raises an error
  on an immutable one.
- *Printed* in SRFI 160's external representation, `#s16(1 2 3)`,
  `#f32(0.10000000149011612)`, `#c64(1.0+2.0i)`, by `write` and `display`
  alike, each element as `write` prints the number; M15-72's reader reads
  it back. `write-@vector` is `write`.
- *`equal?`* (D9's walk): two of one type and length whose elements are
  `eqv?` (flonums by their bits, as `eqv?` compares them), as bytevectors
  are compared; `(equal? (s16vector 1) (u16vector 1))` is false. `eq?` and
  `eqv?` are identity. `equal?`'s hash follows it: `default-hash`'s leaf
  hash (SRFI 128, and so SRFI 125's `equal?` tables) hashes the type and
  the elements, as it hashes a bytevector's, rather than taking the value
  for one that `equal?` compares by identity. That one case in
  `SrfiHashPrimitives` is the task's, as the change to `equal?` that
  makes it needed.
- *Interop*: an array of numbers, as a bytevector is, its elements read
  as the Scheme numbers they are and written as `@vector-set!` checks
  them (an invalid one is an `UnsupportedTypeException`), read-only when
  immutable; its meta object is named after its predicate (`s16vector`).
- *Java leaves, per type.* Each type's `make-@vector`, `@vector`,
  `@vector?`, `-length`, `-ref`, `-set!`, `->list`, `list->@vector`,
  `-copy`, `-copy!`, `-fill!`, `-append`, `->vector`, `vector->@vector`
  and `@?` is a primitive, `%srfi-160-<name>` with the type in the name
  (`%srfi-160-s16vector-ref`), so a message names the procedure the
  program called; the `u8` ones R7RS hasn't are too (`->list`,
  `list->`, `-fill!`, `->vector`, `vector->`, `u8?`). That is 171
  primitives, made from a table of operations and types, not an enum
  constant each: a primitive's factory is one small class that holds its
  operation and type, so still no lambda per primitive (D17). A node holds
  its type in a final field and switches on it as an `int`, which partial
  evaluation folds, so `s16vector-ref` in a compiled loop is a class
  check, a compare of the tag, an index check and a `short[]` load. Its
  storage is fixed by the primitive, so there is nothing to specialize
  on: one node, not a `@Specialization` per storage as `vector-ref`'s.
  The bulk operations copy with `System.arraycopy` (overlapping ranges as
  if through a temporary, as R7RS's `vector-copy!`).
- *The rest is the sample's Scheme*, `at-impl.scm`, ported once:
  written over `%hvector-ref`-style names, which each type's library,
  `(srfi 160 <type>)`, binds by renaming its primitives on import, then
  includes the file and exports its definitions renamed with the type
  (sed's expansion in the sample, by renames here, so one file, not
  twelve). `(srfi 160 base)` is renames only. `(srfi 4)` re-exports
  `(srfi 160 base)`'s ten SRFI 4 types' eight procedures (its
  `@vector->list` takes 160's optional range, which 4's calls don't
  pass).
- *Not here, M15-72's*: reading `#s8(...)`, literals' self-evaluation,
  `syntax-rules`' `equal?` on a literal one, and the prelude image's
  constants (no prelude library has one).
- *Rejected:* `SVector`'s storage strategies with a tag. Every vector
  primitive would have to refuse them, and a strategy generalizes on a
  store where these must refuse one. *Rejected:* records over
  bytevectors, the sample's way for `c64` and `c128` and SRFI 14's for
  char-sets: a record's field load and a byte order's conversion on every
  access, `#<record c64vector>` printed and `equal?` by identity, where
  SRFI 160 has a printed form and plan.md asks for both. *Rejected:* a
  class per type: the same compiled code, eleven copies of the interop
  exports and of the printer's and `equal?`'s cases. *Rejected:* one
  primitive per operation for every type, checking the type in Scheme: a
  call more per access, and messages that name a primitive the program
  didn't call.

**Decisions a task needs first**, each in a design PR of its own
(AGENTS.md "Read first"):

- *Control (SRFI 226).* Decided (M15-58): D4, "SRFI 226 and 248". D4's
  prompts become Scheme's: continuation marks in the dynamic environment,
  keyed by the frame that sets them (and kept by its tail calls, which 226
  makes observable), `call/cc` delimited by the default prompt, R7RS's
  `parameterize`, `dynamic-wind` and `guard` the same as 226's, promises one
  type with R7RS's `delay` and 226's each keeping its own semantics, and
  248 on the same capture as `guard`.
- *Custom ports (SRFI 181).* Its ports call Scheme procedures, so how
  `read-char` and the rest reach them under rule 1.
- *Bodies (SRFI 251).* D14 scopes a body's definitions over the whole
  body, 251 each group over what follows. Decided (M15-57): D14's bodies
  are 251's, a group that defines again what an earlier group defined
  getting 251's nested scope, and `(srfi 251)` exports nothing (D14,
  "Groups of definitions").

**Threads.** SRFI 18, 21, 120, 216 (`parallel-execute`), 230, and 226's
threads, thread locals, interrupts, mutexes and condition variables are in
scope, as a group of their own that waits for a threads decision a later
milestone takes first (D10, "Out of scope").

**The maintainer's calls** (2026-11-21, on the five this decision first
left open):

- *106, sockets: implemented.* Truffle has no socket API of its own (no
  `TruffleFile` for sockets), only the embedder's permission: a context
  built with `IOAccess.newBuilder().allowHostSocketAccess(true)` (or
  `allowAllAccess`) has `Env.isSocketIOAllowed()`, and every SRFI 106
  procedure checks it first and raises a Scheme error that says so when it
  is false. The sockets are JDK `java.nio` socket channels behind
  `@TruffleBoundary`, the one exception to D10's "all I/O goes through the
  Env" (the Env has nothing for sockets). Blocking calls (`connect`,
  `accept`, `recv`) wait through `TruffleSafepoint.setBlockedThreadInterruptible`,
  so cancelling, a time limit or closing the context ends a program stuck
  on the network rather than hanging it. `socket-input-port` and
  `socket-output-port` are binary ports over the channel's streams. Until
  the threads milestone, a server serves one connection at a time.
- *138, `compile-r7rs`: not provided* (the maintainer: "skip"). It is
  standalone-executable tooling, deferred until it is designed with the
  maintainer.
- *203, the SICP picture language: not provided* (the maintainer: "skip").
- *211's low-level sublibraries: not provided* (`er-macro-transformer`,
  `ir-`, `sc-`, `rsc-`, `identifier-syntax`, `variable-transformer`): a
  second macro system. `(srfi 211 syntax-parameter)`, a re-export of SRFI
  139's `define-syntax-parameter` and `syntax-parameterize`, is the only 211
  library, as class b (its bindings are there already, re-exported).
  - *Corrected by M15-54:* this call first named `(srfi 211 syntax-rules)`,
    "a re-export of R7RS's", which SRFI 211 doesn't define (#303 misread
    it). Its libraries are `(srfi 211)` ("all identifiers defined in this
    SRFI"), `low-level`, `explicit-renaming`, `implicit-renaming`,
    `syntax-case`, `identifier-syntax`, `variable-transformer`,
    `with-ellipsis`, `syntax-parameter`, `define-macro`,
    `syntactic-closures` and `presyntax`. Its `syntax-parameter` library
    exports the two forms of which it says *"This syntax is defined in SRFI
    139"*, and is no second macro system, so it is the one provided, by the
    task that adds 139 (D3, "Syntax parameters"). `with-ellipsis`, a
    `syntax-rules` extension, would be a core form, so an expander task of
    its own (a follow-up, not in M15's list); `define-macro` (a
    non-hygienic transformer procedure), `low-level` and `presyntax` belong
    with the low-level libraries the call leaves out, `syntax-case` is
    excluded with it, and `(srfi 211)`, which exports them all, is no
    library. chibi 0.12's `lib/srfi/211/test.sld` tests `identifier-syntax`,
    `variable-transformer` and `er-macro-transformer` alone, so nothing of
    it is vendored: 211's tests are ours (`tests/srfi-ours/211/`), and
    chibi, which has no `(srfi 211 syntax-parameter)`, compares on 139's
    differential tests, which use the same forms.
- *254, ephemerons and guardians: implemented, with inert guardians.*
  Ephemerons are Java weak references (sound: never broken while the value
  reaches the key). A JVM can't resurrect a collected object, so a guardian
  never returns one, which the SRFI's "when it proves" permits; the
  library's documentation says so.

**Order.** docs/srfi.md's "Groups and order": the infrastructure (names,
`src/srfi/`, `vendor-srfi`, the test targets, the docs' list of SRFIs, the
13 R7RS re-exports), then testing (64, 78); then lists, syntax,
comparators and hash tables, generators, numbers, vectors, strings,
formatting, records, the expander, I/O, arrays and the rest in parallel,
each with its stated dependencies; reader syntax after the libraries it
reads into; control after its decision; threads after theirs. A milestone
task takes a few SRFIs of one group.
