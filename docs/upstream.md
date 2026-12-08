# Upstream reports

Bugs in Truffle that this implementation works around or lives with, and two
missing features, each with a reproducer (a minimal one that doesn't use
Scheme, for each bug). Filing them at
<https://github.com/oracle/graal/issues> is a human's call: we haven't filed
any. Each section has the issue text, ready to paste, and an **Upstream
status** line: what oracle/graal's issues, pull requests and `master` say
about it, on the date given. The issue texts name the release each bug was
found in, 25.5.5.0.3, and 25.6.5.1, which still has it.

All seventeen are in Truffle 25.6.5.1 (Maven Central), on GraalVM CE 25.6.5.1
(JDK 25.0.5.1, `nix develop`), as they were in 25.5.5.0.3; one is Graal's
compiler's (the guard moved out of its loop). An eighteenth, also Graal's
compiler's, was found on 25.6.5.1 (a trapping null check of a compressed
reference, M15-03). Checked on the upgrade to 25.6
(2026-11-25): every inverted test below still passes; the libgraal
reproducer still fails with the same `ClassCastException` (it has had its
inverted test since M14-09); `RaceProbe` printed the assertion in 11 of 24
runs (0, 100 and 200 microseconds, 8 each); and the 25.6 DSL processor's
sources still write `instanceof ThreadDeath`. The section on tags the
language doesn't provide came after the upgrade (M14-09), and its test was
written on 25.6.5.1, as were the section on a context exit's stack trace (a
missing feature, M14-03) and its test. 25.6 fixed a sixteenth, *ReportPolymorphism on an operation*
(oracle/graal#14871, found in M5-10): its test failed on 25.6, and its
section, test and workaround went with the upgrade (`Call`'s `doIndirect` is
now `@ReportPolymorphism.Megamorphic`). The section on a full heap during a
libgraal compilation (M14-08's flake, libgraal's `org.graalvm.jniutils`) was
found on 25.6.5.1, and so was the section on on-stack replacement that splits
a call (M14-12), a bug that came with 25.6 and is already reverted on
`master`, and the sections on a resumed frame's stack operands and on a
return-type profile set after its callee's compilation (M14-12).

## The reproducers are inverted tests

Each reproducer is a JUnit test in `tests/scheme/test/upstream/` (package
`scheme.test.upstream`) that asserts the buggy behavior, so it **passes while
the bug is there**. It runs with every other unit test in `bazel test //...`, and
alone with:

```
bazel test //tests:unit_jit_UpstreamAsyncStacksTest //tests:unit_jit_UpstreamAstDepthTest //tests:unit_jit_UpstreamNestedRootSourceTest //tests:unit_jit_UpstreamInterruptTest //tests:unit_jit_UpstreamPreinitializationDeadlockTest //tests:unit_jit_UpstreamContinuationRootTest //tests:unit_jit_UpstreamExitStackTraceTest //tests:unit_jit_UpstreamResumedEntriesTest //tests:unit_jit_UpstreamResumedBreakpointTest //tests:unit_jit_UpstreamResumedOperandTest //tests:unit_jit_UpstreamHoistedNullGuardTest //tests:unit_jit_UpstreamInstrumentedBoundaryTest //tests:unit_jit_UpstreamUnprovidedTagTest //tests:unit_jit_UpstreamOsrSplitDeadlockTest //tests:unit_jit_UpstreamUncheckedReturnProfileTest //tests:unit_jit_UpstreamUncompressedNullCheckTest //tests:unit_jit_UpstreamRecursiveDeoptCycleTest //tests:unit_jit_UpstreamUnprofiledArgumentTest
```

When a Truffle upgrade fixes a bug, its test fails. Then remove the
workaround it names, the test, and the section here. Don't "fix" the test to
expect the bug again.

The tests share a tiny language that has nothing to do with Scheme,
`UpstreamLanguage` (id `upstream-repro`): every program is one statement that
returns 42, in as many nested expressions as the program starts with `(`. Its roots are `UpstreamRoot`, a `@GenerateBytecode` root with tag
instrumentation and one trivial operation (the DSL warns if a root has none).
The tests of yields build `UpstreamYieldRoot` (yields) and
`UpstreamTaggedYieldRoot` (yields and tags) themselves, and
`UpstreamResumedEntriesTest` has GraalVM's tools on its module path, which it
drives through their options. `UpstreamTagInstrument` is an instrument whose
listener's filter names the tags a test chooses.

| Bug | Test | Our workaround |
|---|---|---|
| [Nested root source sections](#nested-root-source-sections) | `UpstreamNestedRootSourceTest` | `CodeGenerator.usable` (`src/compiler/scheme/compiler/CodeGenerator.java`) |
| [Empty asynchronous stacks](#empty-asynchronous-stacks) | `UpstreamAsyncStacksTest` | `DebuggerTest.frameNames`, `SpilledFramesTest.everyFrameOnceAtEveryLevelDownAndBackUp` and `describe` (`tests/scheme/test/`) |
| [ThreadDeath in generated roots](#threaddeath-in-generated-roots) | none (a compiler warning, not behavior) | `BYTECODE_ROOT_JAVACOPTS` (`bazel/java.bzl`) |
| [Interrupting a Bytecode DSL root as it returns](#interrupting-a-bytecode-dsl-root-as-it-returns) | `UpstreamInterruptTest` | `UpstreamWorkarounds.interruptsAtARootsReturn`, which `InterruptTest`'s and `EmbeddingTest`'s static initializers call (`tests/scheme/test/`) |
| [Context pre-initialization with synchronous compilation](#context-pre-initialization-with-synchronous-compilation) | `UpstreamPreinitializationDeadlockTest` | `ContextPreinitializationTest`'s child JVMs (`tests/scheme/test/`) |
| [Instrumented compilations fail in libgraal](#instrumented-compilations-fail-in-libgraal) | `UpstreamInstrumentedBoundaryTest` | `bazel-bin/scheme` runs Graal compiled for HotSpot for it (`launcher_vm_args`, `tests/harness/harness.py`); `SchemeMain` rejects it with libgraal and in the native launcher |
| [A full heap during a libgraal compilation](#a-full-heap-during-a-libgraal-compilation) | none (a race with the heap; the reproducer is below) | `bazel-bin/scheme`'s JVM writes its console output on standard error, and only when the options ask for it (`launcher_vm_args`, `tests/harness/harness.py`; design.md D17, "The VM's output") |
| [MaxASTDepth on Bytecode DSL roots](#maxastdepth-on-bytecode-dsl-roots) | `UpstreamAstDepthTest` | Under `UNTRUSTED` only, which requires the limit: the compiler builds the guest's roots with `BytecodeConfig.COMPLETE` (`ProgramCompiler.generate`, `SchemeContext.materializesTags`); elsewhere the limit isn't enforced |
| [Continuation roots are never internal](#continuation-roots-are-never-internal) | `UpstreamContinuationRootTest` | `PromptDriver.unwind` and `SchemeError.location` (`src/runtime/scheme/runtime/`) |
| [An engine that closes as the JVM exits](#an-engine-that-closes-as-the-jvm-exits) | none (a race; the reproducer is below) | `SchemeMain`'s warm-up closes under a lock the program's thread takes before the JVM exits (`src/launcher/scheme/launcher/`) |
| [Tools take a resumption for an entry](#tools-take-a-resumption-for-an-entry) | `UpstreamResumedEntriesTest` | none: docs/usage.md's tools table says the CPU tracer's and coverage's counts include resumed frames |
| [A breakpoint is hit again when its frame resumes](#a-breakpoint-is-hit-again-when-its-frame-resumes) | `UpstreamResumedBreakpointTest` | none: docs/usage.md's tools table says so |
| [A guard that can only fail is moved out of its loop](#a-guard-that-can-only-fail-is-moved-out-of-its-loop) | `UpstreamHoistedNullGuardTest` | `BoxRef`, `BoxSet`, `LoadCaptured` and `PatchCaptured` test their operand's type instead of casting it (`SchemeRootNode`, `src/runtime/scheme/runtime/`) |
| [A trapping null check of a compressed reference drops its speculation](#a-trapping-null-check-of-a-compressed-reference-drops-its-speculation) | `UpstreamUncompressedNullCheckTest` | `SString` tests its `wide` array for null where it reads it (`SString.wideCodePoints`, `src/runtime/scheme/runtime/value/`) |
| [Tags the language doesn't provide](#tags-the-language-doesnt-provide) | `UpstreamUnprovidedTagTest` | `SchemeLanguage` provides every tag a tool we know of names: `DebuggerTags.AlwaysHalt`, which no node carries, and the variable tags (`src/runtime/scheme/runtime/SchemeLanguage.java`, design.md D13) |
| [On-stack replacement that splits a call, with synchronous compilation](#on-stack-replacement-that-splits-a-call-with-synchronous-compilation) | `UpstreamOsrSplitDeadlockTest` | The compile modes run without on-stack replacement (`-Dpolyglot.engine.OSR=false`: `bazel/junit.bzl`, `Launch.COMPILE_VM_ARGS` in `tests/driver/`, `COMPILE_VM_ARGS` in `tests/harness/harness.py`) |
| [A resumed frame's stack operands keep their old tags](#a-resumed-frames-stack-operands-keep-their-old-tags) | `UpstreamResumedOperandTest` | An operand an operation may read unboxed is evaluated into a local before a call that can suspend the frame, or after it (`CodeGenerator.heldOperands`, `src/compiler/scheme/compiler/CodeGenerator.java`) |
| [A return-type profile set after its callee's compilation](#a-return-type-profile-set-after-its-callees-compilation) | `UpstreamUncheckedReturnProfileTest` | The compile modes run without return-type speculation (`-Dpolyglot.engine.ReturnTypeSpeculation=false`, where they set `engine.OSR=false`) |
| [A deopt in an inlined level of a recursion, with synchronous compilation](#a-deopt-in-an-inlined-level-of-a-recursion-with-synchronous-compilation) | `UpstreamRecursiveDeoptCycleTest` | The compile modes allow a deopt one repeat (`-Dpolyglot.compiler.DeoptCycleDetectionAllowedRepeats=1`, where they set `engine.OSR=false`) |
| [An argument type only compiled code passes](#an-argument-type-only-compiled-code-passes) | `UpstreamUnprofiledArgumentTest` | The compile modes run without argument type speculation (`-Dpolyglot.engine.ArgumentTypeSpeculation=false`, where they set `engine.OSR=false`) |
| [A resumed frame returns to what resumed it](#a-resumed-frame-returns-to-what-resumed-it) (a feature request) | `SteppingTest.aStepOutOfAFrameResumedFromTheHeapStopsInThePrompt` (Scheme) | none: docs/usage.md says to step into from the prompt |
| [A context exit's stack trace is the Java stack's](#a-context-exits-stack-trace-is-the-java-stacks) (a feature request) | `UpstreamExitStackTraceTest` | none: design.md D8 says an exit's trace leaves out a prompt's pending frames, and `EmbeddingTest.exitsAreLocatedAtTheProgramsCall` asserts each mode's trace, without them under torture |

## Nested root source sections

**Found in** M5-05 (#97). **Test:** `UpstreamNestedRootSourceTest`.

**Upstream status** (checked 2026-11-17): still present on `master`, and
unreported (no issue or pull request found). The search in
[`BuilderElement`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.dsl.processor/src/com/oracle/truffle/dsl/processor/bytecode/generator/BuilderElement.java#L2083-L2101)
is unchanged since the Bytecode DSL landed: the issue text is ready to file.

A Bytecode DSL root built while another root is being built (in Scheme, every
lambda's root, which is built inside the root that makes its closure) gets its
source sections in the outermost open `Source`, not in the `Source` it opened
itself.

- **Expected:** the nested root's section `[0, 5)` is in `inner.txt`:
  `INNER`. That is what the same root gets when it is built alone (the test's
  control case).
- **Actual:** it is in `outer.txt`: `outer`. When the outer `Source` is
  shorter than the section, the section is out of its bounds, and tools that
  read it fail with "Invalid source section bounds".
- **Cause** (in the generated builder): `beginSourceSectionPrefix` walks the
  operation stack of each root being built, innermost first, looking for a
  `Source` operation. `break loop` leaves the inner `for` loop when it finds
  one, but the `while` loop goes on to the parent root, so the outermost
  `Source` overwrites `foundSourceIndex`.
- **Our workaround:** `CodeGenerator.usable` leaves out any section that the
  builder would put in the wrong `Source`; the code it covers reports the
  enclosing section instead. Building roots flat (not nested) avoids the bug,
  but then a root gets no section of its own, since the builder gives a root
  its section only from an enclosing open section.

### Issue text

````markdown
**Title:** Bytecode DSL: a nested root's source sections are attributed to the outermost open Source

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3

A root built while another root is being built (`beginRoot` inside another root's body)
gets its source sections in the outermost enclosing `Source`, not in the `Source` it
opened itself. Built alone, the same root gets the right `Source`.

Reproducer (`UpstreamLanguage` is any `TruffleLanguage`; the root is passed none):

```java
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableTagInstrumentation = true)
public abstract class UpstreamRoot extends RootNode implements BytecodeRootNode {
    protected UpstreamRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Operation
    public static final class Identity {
        @Specialization
        static Object doObject(Object value) {
            return value;
        }
    }
}
```

```java
static final Source OUTER = Source.newBuilder("x", "outer source text", "outer.txt").build();
static final Source INNER = Source.newBuilder("x", "INNER", "inner.txt").build();

/** Builds a root whose only code is in section [0, 5) of INNER: alone, or nested in another root. */
static UpstreamRoot buildInner(boolean nested) {
    UpstreamRoot[] inner = new UpstreamRoot[1];
    UpstreamRootGen.create(null, BytecodeConfig.WITH_SOURCE, b -> {
        if (nested) {
            b.beginRoot();
            b.beginSource(OUTER);
            b.beginSourceSection(0, OUTER.getLength());
            b.beginBlock();
        }

        b.beginRoot();
        b.beginSource(INNER);
        b.beginSourceSection(0, 5);
        b.beginReturn();
        b.emitLoadConstant(1);
        b.endReturn();
        b.endSourceSection();
        b.endSource();
        inner[0] = b.endRoot();

        if (nested) {
            b.beginReturn();
            b.emitLoadConstant(0);
            b.endReturn();
            b.endBlock();
            b.endSourceSection();
            b.endSource();
            b.endRoot();
        }
    });
    return inner[0];
}

static String location(UpstreamRoot root) {
    SourceSection section = root.getBytecodeNode().getSourceLocation(0);
    return section.getSource().getName() + " [" + section.getCharIndex() + ", "
                    + section.getCharEndIndex() + ") " + section.getCharacters();
}

// Built alone: "inner.txt [0, 5) INNER", as expected.
location(buildInner(false));
// Nested: "outer.txt [0, 5) outer". Expected "inner.txt [0, 5) INNER".
location(buildInner(true));
```

If `OUTER` is shorter than the nested section, the section is out of `OUTER`'s bounds, and
tools that read it (the debugger, for instance) fail with "Invalid source section bounds".

Cause: in the generated builder, `beginSourceSectionPrefix` looks for the enclosing `Source`
operation in each root being built, innermost first:

```java
while (currentState != null) {
    loop: for (int i = currentState.operationSp - 1; i >= 0; i--) {
        ...
        case Operations.SOURCE :
            foundSourceIndex = sourceData.getSourceIndex();
            break loop;
    }
    currentState = currentState.parent;
}
```

`break loop` only leaves the `for` loop, so the search goes on into the parent roots, and the
outermost `Source` wins. It should stop at the first `Source` it finds.
````

## Empty asynchronous stacks

**Found in** M6-04 (#98), again in #102. **Test:** `UpstreamAsyncStacksTest`.

**Upstream status** (checked 2026-11-17): still present on `master`, and
unreported (no issue or pull request found).
[`SuspendedEvent.java`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.api.debug/src/com/oracle/truffle/api/debug/SuspendedEvent.java#L1020-L1024)
is unchanged since 25.5 and still tests `size > 0`, which confirms the cause
above from source: the issue text is ready to file.

When no frame of a suspended program has an asynchronous stack,
`SuspendedEvent.getAsynchronousStacks()` returns a list whose `size()` is 0
but whose iterator throws `IndexOutOfBoundsException` from its first
`hasNext()`. A `for` loop over it fails, though the list says it is empty.

- **Expected:** the loop runs zero times.
- **Actual:** `IndexOutOfBoundsException: Index: -1, Size: 0`, from
  `SuspendedEvent$DebugAsyncStackFrameLists.fillStacks`, which reads
  `stacks.get(stacks.size() - 1)` while `stacks` is empty.
- **Cause** (from the bytecode; we have no sources for 25.5): the constructor
  sets `size = 0` when no frame has an asynchronous stack. `fillStacks(index)`
  returns early only when `size > 0 && index >= size`, so with `size == 0` it
  goes on to look for more stacks after the last one it has, which is
  `stacks.get(-1)`. `size()` returns the 0 without calling `fillStacks`, so
  `size()` and `isEmpty()` work, and `get(i)` and `iterator()` don't.
  `DebugException.getDebugAsynchronousStacks()` builds the same list class
  (not tested here).
- **Our workaround:** in tests only. `DebuggerTest.frameNames` loops by index
  (`for (int i = 0; i < stacks.size(); i++)`), and
  `SpilledFramesTest.everyFrameOnceAtEveryLevelDownAndBackUp` only asks
  `describe` for the asynchronous stack when frames are pending. A debugger
  front end that iterates the list (Chrome inspector, DAP) could hit the bug
  with any language.

### Issue text

````markdown
**Title:** Debugger: iterating an empty `SuspendedEvent.getAsynchronousStacks()` throws IndexOutOfBoundsException

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3

When no frame of a suspended program has an asynchronous stack (the common case:
`RootNode.findAsynchronousFrames` returns null), `SuspendedEvent.getAsynchronousStacks()`
returns a list whose `size()` is 0, but whose iterator throws from its first `hasNext()`:

```
java.lang.IndexOutOfBoundsException: Index: -1, Size: 0
    at java.base/java.util.LinkedList.get(...)
    at com.oracle.truffle.api.debug.SuspendedEvent$DebugAsyncStackFrameLists.fillStacks(...)
    at com.oracle.truffle.api.debug.SuspendedEvent$DebugAsyncStackFrameLists$Itr.hasNext(...)
```

Reproducer, with any language whose programs have a statement (ours, `upstream-repro`, is a
Bytecode DSL root of one `StatementTag` around `LoadConstant 42`):

```java
List<Integer> sizes = new ArrayList<>();
List<Throwable> thrown = new ArrayList<>();
try (Context context = Context.create("upstream-repro")) {
    Debugger debugger = Debugger.find(context.getEngine());
    try (DebuggerSession session = debugger.startSession(event -> {
        List<List<DebugStackTraceElement>> stacks = event.getAsynchronousStacks();
        sizes.add(stacks.size());
        try {
            for (List<DebugStackTraceElement> stack : stacks) {
                sizes.add(stack.size());
            }
        } catch (RuntimeException e) {
            thrown.add(e);
        }
    })) {
        session.suspendNextExecution();
        context.eval("upstream-repro", "x");
    }
}
// sizes == [0], as expected; but thrown == [IndexOutOfBoundsException: Index: -1, Size: 0].
// Expected: no exception (the loop runs zero times).
```

Cause (from the 25.5 bytecode): when no frame has an asynchronous stack, the
`DebugAsyncStackFrameLists` constructor sets `size = 0`. `fillStacks(index)` returns early only
when `size > 0 && index >= size`, so with `size == 0` it goes on to search for more stacks after
the last one it has, `stacks.get(stacks.size() - 1)`, which is `stacks.get(-1)`. `size()` and
`isEmpty()` don't call `fillStacks` when `size >= 0`, so they work; `get(i)` and `iterator()`
don't. Testing `size >= 0` instead of `size > 0` would fix it. `DebugException.getDebugAsynchronousStacks()`
builds the same list class.
````

## ThreadDeath in generated roots

**Found in** #131. **Test:** none. It's a compiler warning, not behavior, and
the build shows it: drop `bytecode_root = True` from `//src/runtime` and javac
fails on it.

**Upstream status** (checked 2026-11-17): still present on `master`, and
unreported (no issue or pull request found). `master`'s
[`BytecodeNodeElement`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.dsl.processor/src/com/oracle/truffle/dsl/processor/bytecode/generator/BytecodeNodeElement.java#L2223)
and `AbstractBytecodeNodeElement` still emit `instanceof ThreadDeath`, and
[`FixWarningsVisitor`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.dsl.processor/src/com/oracle/truffle/dsl/processor/java/transform/FixWarningsVisitor.java#L101-L107),
unchanged since 25.5, still adds only `"deprecation"`: the issue text is
ready to file.

Every class the Bytecode DSL generates for a `@GenerateBytecode` root refers
to `java.lang.ThreadDeath`, which JDK 20 deprecated for removal, so javac
warns (`[removal]`) on generated code. The processor's own
`@SuppressWarnings` on the class has `"deprecation"`, which doesn't cover
removal warnings.

- **Expected:** generated code compiles without warnings under javac's
  defaults, as the DSL's other generated code does.
- **Actual:** `warning: [removal] ThreadDeath in java.lang has been deprecated
  and marked for removal`, once per root without tag instrumentation (the
  handler loop of `handleException`) and twice with it (also
  `resolveThrowable`). With `-Xlint:-removal`, javac prints a note instead
  (`... uses or overrides a deprecated API that is marked for removal`).
- **Cause** (from the processor's sources jar): `BytecodeNodeElement.createHandleException`
  writes `throwable instanceof ThreadDeath` whatever the root's
  configuration, and `createIsUnwindException` and (with tag
  instrumentation) the generated `resolveThrowable` do too. `FixWarningsVisitor`
  adds `"deprecation"` to the class's `@SuppressWarnings` when it sees a
  deprecated element, but never `"removal"` for one deprecated for removal.
- **Our workaround:** the libraries with a Bytecode DSL root (`//src/runtime`,
  and the tests' `UpstreamRoot`) compile with `-Xlint:-removal -XDsuppressNotes`
  (`BYTECODE_ROOT_JAVACOPTS`); every other library keeps removal warnings
  as errors. A generated class can't carry a `@SuppressWarnings` of ours, and
  the processor has no option for it.

### Issue text

````markdown
**Title:** Bytecode DSL: generated roots use `java.lang.ThreadDeath` without suppressing `removal` warnings

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3

Compiling any `@GenerateBytecode` root with javac's default lint settings warns on the
generated code, because it tests `throwable instanceof java.lang.ThreadDeath` (deprecated for
removal since JDK 20). A build with `-Werror` fails; one with `-Xlint:-removal` prints a note per
generated root.

Reproducer (compile with `truffle-api` on the class path and `truffle-dsl-processor` on the
processor path):

```java
package repro;

import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.bytecode.BytecodeRootNode;
import com.oracle.truffle.api.bytecode.GenerateBytecode;
import com.oracle.truffle.api.bytecode.Operation;
import com.oracle.truffle.api.dsl.Specialization;
import com.oracle.truffle.api.frame.FrameDescriptor;
import com.oracle.truffle.api.nodes.RootNode;

@GenerateBytecode(languageClass = MinRoot.Lang.class)
public abstract class MinRoot extends RootNode implements BytecodeRootNode {

    protected MinRoot(Lang language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    public abstract static class Lang extends TruffleLanguage<Object> {
    }

    @Operation
    public static final class Identity {
        @Specialization
        static Object doObject(Object value) {
            return value;
        }
    }
}
```

```
$ javac -proc:full -processorpath truffle-dsl-processor-25.5.5.0.3.jar -cp truffle-api-25.5.5.0.3.jar:... -d out -s out repro/MinRoot.java
out/repro/MinRootGen.java:2119: warning: [removal] ThreadDeath in java.lang has been deprecated and marked for removal
                if (throwable instanceof java.lang.ThreadDeath) {
                                                  ^
1 warning
```

The generated class is annotated `@SuppressWarnings({"javadoc", "serial", "unused", "deprecation",
"static-method"})`; `"deprecation"` doesn't cover removal warnings. The reference comes from
`BytecodeNodeElement.createHandleException` (unconditionally), `createIsUnwindException`, and, with
`enableTagInstrumentation = true`, the generated `resolveThrowable`. `FixWarningsVisitor` adds
`"deprecation"` when it sees a deprecated element; adding `"removal"` too when the element is
deprecated for removal would fix it.
````

## Interrupting a Bytecode DSL root as it returns

**Found in** M8-06. **Test:** `UpstreamInterruptTest`.

**Upstream status** (checked 2026-11-17): still present on `master` as far
as the source shows, and unreported (no issue or pull request found).
`OptimizedCallTarget` still polls with the root as the location
([L615](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.runtime/src/com/oracle/truffle/runtime/OptimizedCallTarget.java#L615),
[L905](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.runtime/src/com/oracle/truffle/runtime/OptimizedCallTarget.java#L905)),
the interrupt exception still takes the poll's location, and the generated
`findBytecodeIndex` keeps the assertion
([`BytecodeRootNodeElement`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.dsl.processor/src/com/oracle/truffle/dsl/processor/bytecode/generator/BytecodeRootNodeElement.java#L1031)).
GR-72833 (25.6) lets a Truffle exception carry its own bytecode index, which
`TruffleStackTrace.fillIn` uses before calling `findBytecodeIndex`, but the
interrupt exception doesn't set one. The issue text is ready to file.

`Context.interrupt` throws Truffle's interrupt exception at the next safepoint
the interrupted thread polls, with the poll's node as its location. Truffle
also polls when a root returns (`OptimizedCallTarget.executeRootNode` calls
`TruffleSafepoint.poll(rootNode)` after `rootNode.execute`), so an interrupt
that lands there is located at the root itself. With a Bytecode DSL root and
assertions on, filling in the `PolyglotException`'s stack trace then calls
the generated root's `findBytecodeIndex` with the root as the node, which
asserts it isn't one.

- **Expected:** `Context.eval` throws a `PolyglotException` whose
  `isInterrupted()` is true.
- **Actual,** with `-ea`: `AssertionError: A BytecodeRootNode should not be
  used as a call location.`, from the generated `findBytecodeIndex`, out of
  `PolyglotImpl.guestToHostException`. Without assertions the interrupt is
  right (the generated method reads the bytecode index from the frame).
- **Our workaround:** in tests only. The launcher runs without assertions.
  The test classes that interrupt, `InterruptTest` and `EmbeddingTest`, turn
  assertions off in `scheme.runtime.SchemeRootNodeGen` before the class is
  initialized (each test class runs in its own JVM), through
  `UpstreamWorkarounds.interruptsAtARootsReturn`. Any
  embedder that interrupts with assertions on can hit it: in a Scheme loop of
  calls, most interrupts land at a return.

### Issue text

````markdown
**Title:** Bytecode DSL: `Context.interrupt` landing at a root's return poll fails `findBytecodeIndex`'s assertion

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3

`OptimizedCallTarget.executeRootNode` polls a safepoint after the root returns, with the root
node as the location. When `Context.interrupt` lands at that poll in a `@GenerateBytecode`
root, the interrupt exception's location is the root, and filling in the `PolyglotException`'s
stack trace calls the generated `findBytecodeIndex(node, frame)` with it. With assertions
enabled that fails:

```
java.lang.AssertionError: A BytecodeRootNode should not be used as a call location.
    at ...RootGen.findBytecodeIndex(...)
    at com.oracle.truffle.api.nodes.NodeAccessor$AccessNodes.findBytecodeIndex(NodeAccessor.java:208)
    at com.oracle.truffle.api.TruffleStackTrace.fillIn(TruffleStackTrace.java:282)
    at com.oracle.truffle.polyglot.PolyglotExceptionImpl.<init>(PolyglotExceptionImpl.java:130)
    at com.oracle.truffle.polyglot.PolyglotImpl.guestToHostException(PolyglotImpl.java:1224)
    at com.oracle.truffle.polyglot.PolyglotContextImpl.eval(PolyglotContextImpl.java:1920)
    at org.graalvm.polyglot.Context.eval(Context.java:423)
```

Expected: a `PolyglotException` whose `isInterrupted()` is true, as without assertions.

Reproducer, with a language whose program is a Bytecode DSL root of one `StatementTag` around
`Return(LoadConstant 42)` (ours is `upstream-repro`), run with `-ea`: suspend the program at its
statement with the debugger, interrupt from another thread, and resume; the root returns and the
interrupt lands at the poll after it.

```java
AtomicReference<Throwable> thrown = new AtomicReference<>();
CountDownLatch suspended = new CountDownLatch(1);
CountDownLatch resume = new CountDownLatch(1);
try (Context context = Context.create("upstream-repro")) {
    try (DebuggerSession session = Debugger.find(context.getEngine()).startSession(event -> {
        suspended.countDown();
        try { resume.await(); } catch (InterruptedException e) { }
    })) {
        session.suspendNextExecution();
        Thread evaluation = new Thread(() -> {
            try {
                context.eval("upstream-repro", "x");
            } catch (Throwable t) {
                thrown.set(t);
            }
        });
        evaluation.start();
        suspended.await();
        Thread interrupt = new Thread(() -> {
            try { context.interrupt(Duration.ZERO); } catch (TimeoutException e) { }
        });
        interrupt.start();
        while (interrupt.getState() != Thread.State.WAITING) {
            Thread.sleep(1);
        }
        resume.countDown();
        evaluation.join();
        interrupt.join();
    }
}
// thrown: AssertionError: A BytecodeRootNode should not be used as a call location.
```

The assertion in the generated `findBytecodeIndex` could accept the root itself (the frame
holds the bytecode index), or the poll could pass a location the root's bytecode node owns.
````

## Context pre-initialization with synchronous compilation

**Found in** M8-07 (#135). **Test:** `UpstreamPreinitializationDeadlockTest`.

**Upstream status** (checked 2026-11-17): still present on `master` as far
as the source shows, and unreported (no issue or pull request found).
[`Engine$ImplHolder`'s initializer](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/sdk/src/org.graalvm.polyglot/src/org/graalvm/polyglot/Engine.java#L203-L211),
[`createPolyglotThreadScope`](https://github.com/oracle/graal/blob/cd3747b70d9ece13c37de1471a7917af49652822/truffle/src/com.oracle.truffle.polyglot/src/com/oracle/truffle/polyglot/EngineAccessor.java#L2143-L2145)
and `HotSpotTruffleRuntime.ensureInitialized` are unchanged since 25.5. The
open, work-in-progress
[oracle/graal#14788](https://github.com/oracle/graal/pull/14788) (GR-79669,
pre-initialized explicit engines) touches `Engine` but not this path. The
issue text is ready to file.

On HotSpot, Truffle pre-initializes a context in the first use of the
polyglot API when the system property
`polyglot.image-build-time.PreinitializeContexts` is set, as native-image
does at build time: `Engine$ImplHolder`'s class initializer calls
`PolyglotImpl.preInitializeEngine`. With
`-Dpolyglot.engine.BackgroundCompilation=false` (part of our compile mode;
`CompileImmediately` isn't needed), that process deadlocks.

- **Expected:** the process runs as it does with background compilation (the
  test's control case): the first context is the pre-initialized one,
  patched, and its program prints 42.
- **Actual:** `Context.create` never returns. The test gives the child JVM
  20 seconds, then has it dump its threads, and kills it:
  - `main` is in `Engine$ImplHolder.<clinit>` →
    `PolyglotEngineImpl.preInitialize` → `addContext` →
    `ensureRuntimeInitialized`, where
    `HotSpotTruffleRuntime.ensureInitialized` waits for the runtime's first
    compilation (`OptimizedTruffleRuntime.finishCompilation` →
    `CompilationTask.awaitCompletion`).
  - `TruffleCompilerThread-<n>` hasn't started that compilation: its
    thread factory calls `EngineAccessor$EngineImpl.createPolyglotThreadScope`
    → `PolyglotImpl.findInstance` → `Engine.getImpl`, which waits for
    `Engine$ImplHolder`'s class initialization (jstack: "waiting on the Class
    initialization monitor for org.graalvm.polyglot.Engine$ImplHolder").
- **Cause:** the compiler thread needs `Engine$ImplHolder` initialized before
  it can compile anything, and the class initializer waits for a compilation
  when compilation is synchronous. It happens before any language is
  involved: the property's value doesn't matter (an empty value or an
  unknown language hangs the same way), and on every run, since the compiler
  thread is always created inside the class initializer.
- **Our workaround:** in tests only. `ContextPreinitializationTest` runs each
  check in a child JVM that sets the property and doesn't take the test JVM's
  engine options, so its compile-mode run doesn't hang. Native-image doesn't
  compile at build time, so `//:scheme-native`'s pre-initialized context is
  unaffected. An embedder that sets the property on HotSpot with
  `BackgroundCompilation=false` hangs.

### Issue text

````markdown
**Title:** HotSpot: context pre-initialization deadlocks with `engine.BackgroundCompilation=false`

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3, on Linux x86_64 and macOS aarch64

On HotSpot, setting `polyglot.image-build-time.PreinitializeContexts` makes the first use of the
polyglot API pre-initialize a context (`Engine$ImplHolder.<clinit>` →
`PolyglotImpl.preInitializeEngine`). With `-Dpolyglot.engine.BackgroundCompilation=false` too, it
deadlocks, every time, before any language code runs:

```java
public static void main(String[] args) {
    try (Context context = Context.create()) { // never returns
        System.out.println("created");
    }
}
```

```
java -Dpolyglot.image-build-time.PreinitializeContexts= -Dpolyglot.engine.BackgroundCompilation=false \
    --module-path <polyglot, truffle-api, truffle-runtime, truffle-compiler, ...> --add-modules ALL-MODULE-PATH Main
```

(The property's value doesn't matter: naming a language that supports pre-initialization hangs the
same way. Without `BackgroundCompilation=false` it prints `created`.)

The main thread waits for the runtime's first compilation inside `Engine$ImplHolder`'s class
initializer:

```
"main" WAITING (parking)
    at java.util.concurrent.FutureTask.get(FutureTask.java:192)
    at com.oracle.truffle.runtime.CompilationTask.awaitCompletion(CompilationTask.java:197)
    at com.oracle.truffle.runtime.OptimizedTruffleRuntime.uninterruptibleWaitForCompilation(OptimizedTruffleRuntime.java:871)
    at com.oracle.truffle.runtime.OptimizedTruffleRuntime.finishCompilation(OptimizedTruffleRuntime.java:847)
    at com.oracle.truffle.runtime.OptimizedCallTarget.maybeWaitForTask(OptimizedCallTarget.java:1036)
    at com.oracle.truffle.runtime.hotspot.HotSpotTruffleRuntime.ensureInitialized(HotSpotTruffleRuntime.java:281)
    at com.oracle.truffle.runtime.hotspot.HotSpotTruffleRuntime.createOptimizedCallTarget(HotSpotTruffleRuntime.java:364)
    at com.oracle.truffle.runtime.OptimizedRuntimeSupport.newCallTarget(OptimizedRuntimeSupport.java:88)
    at com.oracle.truffle.api.nodes.RootNode.initializeTarget(RootNode.java:463)
    at com.oracle.truffle.api.nodes.RootNode.getCallTarget(RootNode.java:451)
    at com.oracle.truffle.polyglot.PolyglotEngineImpl.ensureRuntimeInitialized(PolyglotEngineImpl.java:531)
    at com.oracle.truffle.polyglot.PolyglotEngineImpl.addContext(PolyglotEngineImpl.java:1176)
    at com.oracle.truffle.polyglot.PolyglotContextImpl.preinitialize(PolyglotContextImpl.java:3898)
    at com.oracle.truffle.polyglot.PolyglotEngineImpl.preInitialize(PolyglotEngineImpl.java:1681)
    at com.oracle.truffle.polyglot.PolyglotImpl.preInitializeEngine(PolyglotImpl.java:781)
    at org.graalvm.polyglot.Engine$ImplHolder.debugContextPreInitialization(Engine.java:205)
    at org.graalvm.polyglot.Engine$ImplHolder.<clinit>(Engine.java:210)
    at org.graalvm.polyglot.Engine.getImpl(Engine.java:573)
    at org.graalvm.polyglot.Engine$Builder.build(Engine.java:1027)
    at org.graalvm.polyglot.Context$Builder.build(Context.java:2262)
    at org.graalvm.polyglot.Context.create(Context.java:1055)
```

and the compiler thread that should run that compilation waits for the same class initialization
before it starts:

```
"TruffleCompilerThread-36" RUNNABLE
    at org.graalvm.polyglot.Engine.getImpl(Engine.java:573)
    - waiting on the Class initialization monitor for org.graalvm.polyglot.Engine$ImplHolder
    at java.lang.reflect.Method.invoke(Method.java:565)
    at com.oracle.truffle.polyglot.PolyglotImpl.findImpl(PolyglotImpl.java:166)
    at com.oracle.truffle.polyglot.PolyglotImpl.findInstance(PolyglotImpl.java:177)
    at com.oracle.truffle.polyglot.EngineAccessor$EngineImpl.createPolyglotThreadScope(EngineAccessor.java:2144)
    at com.oracle.truffle.runtime.BackgroundCompileQueue$TruffleCompilerThreadFactory$1.run(BackgroundCompileQueue.java:443)
```

Native-image doesn't compile at image build time, so this only affects the HotSpot path, which is
the one for testing a language's `patchContext` on the JVM. Possible fixes: don't wait for the
runtime's initial compilation (or compile it in the calling thread) during pre-initialization, or
have `createPolyglotThreadScope` find the polyglot implementation without going through
`Engine.getImpl`.
````

## Instrumented compilations fail in libgraal

**Found in** M10-04 (#205 saw `--compiler.InstrumentBoundaries` print nothing). **Test:**
`UpstreamInstrumentedBoundaryTest` (M14-09): a `RootNode` whose loop calls a `@TruffleBoundary`
method, compiled with `compiler.InstrumentBoundaries` in a child JVM on libgraal
(`-XX:+UseJVMCINativeLibrary`), fails with the `ClassCastException` below; the control case, the
same child on Graal compiled for HotSpot (`-XX:-UseJVMCINativeLibrary`), compiles it and prints
the boundary's count. Each case needs a JVM of its own: a JVM's Truffle compiler takes the
options of the first engine that compiles (`PartialEvaluator.initialize`), so in a JVM that has
compiled without the option, a later engine's `compiler.InstrumentBoundaries` instruments nothing,
and the compilation succeeds. The bug is in the Graal compiler as built into libgraal and into a
native image, not in Truffle's API.

**Upstream status** (checked 2026-11-26): no issue or pull request found for
`InstrumentBoundaries` with this exception.

With `compiler.InstrumentBoundaries` or `compiler.InstrumentBranches` (or their deprecated
`engine.` names) on, every Truffle compilation that instruments a boundary or a branch fails in
libgraal, GraalVM CE 25.5.5.0.3's default compiler on HotSpot, while lowering a `LoadIndexed`
from the instrumentation's counter table, a `SnippetObjectConstant` that libgraal's constant
reflection can't read:

```
java.lang.ClassCastException: jdk.graal.compiler.hotspot.SnippetObjectConstant cannot be cast to jdk.vm.ci.hotspot.HotSpotObjectConstantImpl
	at jdk.vm.ci.hotspot.HotSpotConstantReflectionProvider.readArrayLength(HotSpotConstantReflectionProvider.java:81)
	at jdk.graal.compiler.nodes.ConstantNode.findLength(ConstantNode.java:546)
	at jdk.graal.compiler.nodes.util.GraphUtil.arrayLength(GraphUtil.java:872)
	at jdk.graal.compiler.nodes.java.ArrayLengthNode.readArrayLength(ArrayLengthNode.java:206)
	at jdk.graal.compiler.replacements.DefaultJavaLoweringProvider.readOrCreateArrayLength(DefaultJavaLoweringProvider.java:1553)
	at jdk.graal.compiler.replacements.DefaultJavaLoweringProvider.getBoundsCheck(DefaultJavaLoweringProvider.java:1544)
	at jdk.graal.compiler.replacements.DefaultJavaLoweringProvider.lowerLoadIndexedNode(DefaultJavaLoweringProvider.java:576)
	...
	at jdk.graal.compiler.truffle.TruffleCompilerImpl.compilePEGraph(TruffleCompilerImpl.java:659)
	at jdk.graal.compiler.libgraal.truffle.LibGraalTruffleEntryPoints.doCompile(LibGraalTruffleEntryPoints.java:207)
```

Compilation failures aren't printed by default (`engine.CompilationFailureAction=Silent`), so the
program runs in the interpreter and the *"Execution profile"* printed at exit is empty: the option
looks ignored. Reproduce in any embedding on libgraal (the launcher rejects the option there now),
with a loop that calls a boundary (`number->string`):

```java
try (Context context = Context.newBuilder("scheme").allowExperimentalOptions(true)
                .option("compiler.InstrumentBoundaries", "true").option("engine.BackgroundCompilation", "false")
                .option("engine.CompilationFailureAction", "Print").build()) {
    context.eval("scheme", """
                    (import (scheme base))
                    (define (h i acc) (if (= i 0) acc (h (- i 1) (+ acc (string-length (number->string i))))))
                    (h 1000000 0)
                    """);
}
```

With
`-XX:-UseJVMCINativeLibrary` (Graal compiled for HotSpot) the same compilations succeed and the
profile lists the boundaries (`NumberPrimitives$NumberToString.invoke`, `SString.of`). The native
launcher's runtime compiler (SubstrateVM) stops the process instead: *"Fatal error: guarantee
failed"*, status 134.

- **Expected:** the instrumented compilations succeed and the profile is printed at exit, as with
  Graal compiled for HotSpot.
- **Actual:** every instrumented compilation fails with the `ClassCastException` above (libgraal),
  or the process dies (native image).

## A full heap during a libgraal compilation

**Found in** M14-08's flake: Buildkite #821 saw `//tests:memory_launcher`'s heap-deep print this
stack trace on standard output, before the program's own output. **Test:** none. It is a race
with the heap. Before the workaround, the launcher printed it in 20 of 100 runs of heap-deep on this
Mac (load 120-133). The reproducer below, which uses no Scheme, printed it in 1 of 40 child JVMs.
It is libgraal's bug (`org.graalvm.jniutils`, in GraalVM's SDK), not Truffle's API.

**Upstream status** (checked 2026-11-26): no issue or pull request found for
`JNIExceptionWrapperEntryPoints` or *"Failed to load org.graalvm.jniutils"*.
`JNIExceptionWrapper.throwInHotSpot` and `getEntryPoints` are the same on `master`.

When the HotSpot heap fills while libgraal handles a Truffle compilation's failure, libgraal prints
a Java stack trace to HotSpot's console output. That is the process's standard output by default.
The sequence (`TruffleCompilerImpl.doCompile`, `LibGraalTruffleEntryPoints.doCompile`):

1. A compilation fails. In our case it is a retryable bailout, because the root isn't ready for
   compilation.
2. Handling the failure calls into HotSpot (`isSuppressedFailure` or `onCompilationFailed`, each
   through `createStringSupplier`), and that call runs out of memory.
3. To wrap the pending `OutOfMemoryError`, libgraal needs the HotSpot class
   `JNIExceptionWrapperEntryPoints`. It looks the class up lazily, on the first exception it
   wraps, and the lookup fails with the heap full: `InternalError: Failed to load
   org.graalvm.jniutils.JNIExceptionWrapperEntryPoints`.
4. `throwInHotSpot` can't rethrow that into HotSpot either: creating the HotSpot exception needs
   the same class. So it calls `original.printStackTrace()`.
5. In libgraal, that write goes through the `_log` hook HotSpot gives its isolates, to HotSpot's
   `tty`. `-XX:+DisplayVMOutputToStderr` moves it to standard error (19 of 100 runs).
   `-Djdk.graal.LogFile` doesn't take it, and neither does any Truffle option, since the failure's
   own handling is what fails.

```
java.lang.InternalError: Failed to load org.graalvm.jniutils.JNIExceptionWrapperEntryPoints
	at org.graalvm.jniutils/org.graalvm.jniutils.JNIExceptionWrapper$ExceptionHandlerContext.throwJNIExceptionWrapper(JNIExceptionWrapper.java:266)
	at org.graalvm.jniutils/org.graalvm.jniutils.JNIExceptionWrapper$ExceptionHandler$1.handleException(JNIExceptionWrapper.java:278)
	at org.graalvm.jniutils/org.graalvm.jniutils.JNIExceptionWrapper.wrapAndThrowPendingJNIException(JNIExceptionWrapper.java:161)
	at org.graalvm.jniutils/org.graalvm.jniutils.JNICalls.callStaticJObject(JNICalls.java:146)
	at LibGraalClassLoader//jdk.graal.compiler.libgraal.truffle.FromLibGraalCalls.callJObject(FromLibGraalCalls.java:81)
	at LibGraalClassLoader//jdk.graal.compiler.libgraal.truffle.HSTruffleCompilerRuntimeGen.callCreateStringSupplier(HSTruffleCompilerRuntimeGen.java:57)
	at LibGraalClassLoader//jdk.graal.compiler.libgraal.truffle.HSTruffleCompilerRuntime.isSuppressedFailure(HSTruffleCompilerRuntime.java:173)
	at LibGraalClassLoader//jdk.graal.compiler.truffle.TruffleCompilerImpl.isSuppressedFailure(TruffleCompilerImpl.java:842)
	at LibGraalClassLoader//jdk.graal.compiler.truffle.TruffleCompilerImpl.doCompile(TruffleCompilerImpl.java:248)
	at LibGraalClassLoader//jdk.graal.compiler.truffle.TruffleCompilerImpl.doCompile(TruffleCompilerImpl.java:213)
	at LibGraalClassLoader//jdk.graal.compiler.libgraal.truffle.LibGraalTruffleEntryPoints.doCompile(LibGraalTruffleEntryPoints.java:207)
	Suppressed: java.lang.InternalError: Failed to load org.graalvm.jniutils.JNIExceptionWrapperEntryPoints
		at LibGraalClassLoader//jdk.graal.compiler.libgraal.truffle.LibGraalTruffleEntryPoints.doCompile(LibGraalTruffleEntryPoints.java:213)
```

- **Expected:** nothing printed. The compilation's failure is dropped, as any other is
  (`engine.CompilationFailureAction=Silent`), and the program gets the `OutOfMemoryError`.
- **Actual:** the stack trace above, in the program's standard output.
- **Where we hit it:** a Scheme procedure whose first recursion descends without end (heap-deep)
  isn't ready for compilation (`SchemeRootNode.prepareForCompilation`, M9-01). Truffle retries
  its compilation all the time: `--engine.TraceCompilationDetails` counted 606 retryable bailouts
  in about 3 s. So a failure's handling is almost always running when the spilled frames fill the
  heap.
- **Our workaround:** `bazel-bin/scheme` starts its JVM with HotSpot's console output on standard
  error. It also turns that output off unless the options ask for more than the heap's and stacks'
  sizes and system properties (design.md D17, "The VM's output"; `LAUNCHER_OUTPUT_VM_ARGS` and
  `LAUNCHER_QUIET_VM_ARGS`, `tests/harness/harness.py`). After it: 0 of 100 runs of heap-deep at
  the same load, and `//tests:memory_launcher` passed 50 of 50 runs on the executors (`--runs_per_test=50`;
  `main` failed 2 of 50 there, both a warm-up thread's uncaught `OutOfMemoryError`, D8). The native launcher has no libgraal: the compiler runs in the image, with no JNI
  between them.

### Issue text

````markdown
**Title:** libgraal prints a stack trace on HotSpot's console output when the heap fills during a Truffle compilation's failure handling: "Failed to load org.graalvm.jniutils.JNIExceptionWrapperEntryPoints"

**Version:** GraalVM CE 25.6.5.1 (JDK 25.0.5.1), libgraal; `JNIExceptionWrapper` is unchanged on `master`

When the HotSpot heap is full while libgraal handles a Truffle compilation's failure, libgraal
prints a Java stack trace to HotSpot's `tty`, which is the process's standard output unless
`-XX:+DisplayVMOutputToStderr` is set. The call chain:

1. `TruffleCompilerImpl.doCompile` calls `isSuppressedFailure` (or `notifyCompilableOfFailure` calls
   `onCompilationFailed`).
2. Either one calls `createStringSupplier` in HotSpot, which throws `OutOfMemoryError`.
3. To wrap that exception, `JNIExceptionWrapper.getEntryPoints` must load
   `JNIExceptionWrapperEntryPoints`. It does so lazily, on the first exception it wraps, and the
   load fails with the heap full: `InternalError("Failed to load ...")`.
4. `throwInHotSpot` can't create the HotSpot exception either, so it calls
   `original.printStackTrace()`.

(the trace above)

Reproducer: a root that is never ready for compilation, so that its compilation fails and is
retried all the time, called until the heap is full. Run with `-XX:+UseJVMCINativeLibrary
-Xmx64m -XX:+UseSerialGC`; about 1 run in 40 prints the trace on standard output.

```java
static final class NeverReadyRoot extends RootNode {
    NeverReadyRoot(TruffleLanguage<?> language) { super(language); }
    @Override public Object execute(VirtualFrame frame) { return frame.getArguments()[0]; }
    @Override protected boolean prepareForCompilation(boolean rootCompilation, int tier, boolean lastTier) { return false; }
}

// In an entered context of any language:
CallTarget[] targets = new CallTarget[4];
for (int i = 0; i < targets.length; i++) {
    targets[i] = new NeverReadyRoot(language).getCallTarget();
}
try {
    List<Object> kept = new ArrayList<>();
    for (int i = 0;; i++) {
        kept.add(targets[i % targets.length].call(new long[16]));
    }
} catch (OutOfMemoryError e) {
    System.out.println("filled");
}
```

Two possible fixes. `getEntryPoints` could resolve the class when the isolate attaches, rather
than on the first exception, while the heap has room. Or `throwInHotSpot` could drop (or log
through the compiler's own logging) an exception it can't rethrow when the cause is an
`OutOfMemoryError`, rather than print it on the VM's console output.
````

## MaxASTDepth on Bytecode DSL roots

**Found in** #228 (docs/graalvm-configuration.md: `sandbox.MaxASTDepth=2` let
nested Scheme arithmetic 6 deep run). **Test:** `UpstreamAstDepthTest`.

**Upstream status** (checked 2026-11-17): still present on `master`, and
unreported (no issue or pull request found for `MaxASTDepth`,
`checkAstDepth` or "AST depth"). `SandboxInstrument.java` is the same on
[`master`](https://github.com/oracle/graal/blob/f1cbf78f60d3552f70e88369d635cdf515a074be/truffle/src/com.oracle.truffle.sandbox/src/com/oracle/truffle/sandbox/SandboxInstrument.java#L652-L702)
as at the 25.5.5.0.3 tag; its last change (278f99d, April 2026) is in 25.5.
The issue text is ready to file.

`sandbox.MaxASTDepth` (*"A limit on the maximum expression depth of a guest
language function. Only instrumentable nodes count towards the limit."*)
isn't enforced on a Bytecode DSL root: a program nested deeper than the limit
runs.

- **Expected:** a root deeper than the limit is refused: the context is
  cancelled, *"AST depth limit of 3 nodes exceeded. AST depth: 12."*
- **Actual:** it runs (`42`). The limit is enforced only when another
  instrument has asked for the nested nodes' tags first: with a debugger
  session that steps into expressions (`SourceElement.EXPRESSION`), the same
  program is refused with the message above (the test's control case).
- **Cause** (25.5's
  [`SandboxInstrument`](https://github.com/oracle/graal/blob/e3cb74fceaf6ee4f50366d5ab2bbf602e464475d/truffle/src/com.oracle.truffle.sandbox/src/com/oracle/truffle/sandbox/SandboxInstrument.java#L558-L570)):
  the limit is checked when an execution event node is created for a root's
  `RootTag`. `checkAstDepth` walks the root's children
  ([L682-L702](https://github.com/oracle/graal/blob/e3cb74fceaf6ee4f50366d5ab2bbf602e464475d/truffle/src/com.oracle.truffle.sandbox/src/com/oracle/truffle/sandbox/SandboxInstrument.java#L682-L702))
  and counts the nested `InstrumentableNode`s whose `isInstrumentable()` is
  true (`DepthVisitor`,
  [L652-L680](https://github.com/oracle/graal/blob/e3cb74fceaf6ee4f50366d5ab2bbf602e464475d/truffle/src/com.oracle.truffle.sandbox/src/com/oracle/truffle/sandbox/SandboxInstrument.java#L652-L680)).
  In an AST interpreter those are the expression nodes themselves. A Bytecode
  DSL root's only children are its bytecode node and that node's tag tree
  (`AbstractBytecodeNode.tagRoot`, of generated `TagNode`s), and the tag tree
  holds only the tags that some binding has asked for. The sandbox's binding
  asks for `RootTag` alone, so the walk sees the root's tag and nothing it
  contains.
- **Our workaround:** under `UNTRUSTED`, which requires `sandbox.MaxASTDepth`
  to be set (M11-11, design.md D10, "sandbox.MaxASTDepth under UNTRUSTED"),
  the compiler builds the guest's roots with `BytecodeConfig.COMPLETE`, which
  materializes every tag the language provides as the root is built, as the
  test's debugger session does: 40 nested additions under a limit of 10 are
  refused (*"AST depth limit of 10 nodes exceeded. AST depth: 43."*;
  `SandboxTest.Isolated`). Under the other policies, where the limit is
  optional, Scheme's roots are Bytecode DSL roots with `StatementTag`s and
  `ExpressionTag`s (D13) and the limit isn't enforced;
  docs/graalvm-configuration.md says so. When this is fixed, `WITH_SOURCE`
  does for every policy.

### Issue text

````markdown
**Title:** Sandbox: `sandbox.MaxASTDepth` isn't enforced on Bytecode DSL roots unless another instrument has materialized their tags

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; `SandboxInstrument.java` is unchanged on `master`

`sandbox.MaxASTDepth` measures a root's depth when the root's `RootTag` is first instrumented:
`SandboxInstrument.checkAstDepth` walks the root's children with `NodeUtil.forEachChild` and counts
nested instrumentable nodes. A Bytecode DSL root's children are its bytecode node and that node's
tag tree, and the tag tree holds only the tags some binding has asked for. The sandbox's binding asks
for `RootTag` only, so a Bytecode DSL root of any depth passes the check. Once another instrument
(the debugger stepping into expressions) has materialized the root's `ExpressionTag`s, the same root
is refused, as an AST interpreter's would be.

Reproducer: a Bytecode DSL language with tag instrumentation whose program `((((((((((x))))))))))`
is ten nested `ExpressionTag`s (each around a trivial operation) inside a `StatementTag`:

```java
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableTagInstrumentation = true)
public abstract class UpstreamRoot extends RootNode implements BytecodeRootNode {
    protected UpstreamRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Operation
    public static final class Identity {
        @Specialization
        static Object doObject(Object value) {
            return value;
        }
    }
}
```

```java
// UpstreamLanguage provides RootTag, RootBodyTag, StatementTag and ExpressionTag. Its parse:
Source source = request.getSource();
return UpstreamRootGen.create(this, BytecodeConfig.WITH_SOURCE, b -> {
    b.beginRoot();
    b.beginSource(source);
    b.beginSourceSection(0, source.getLength());
    b.beginTag(StandardTags.StatementTag.class);
    b.beginReturn();
    int depth = 0;
    while (depth < source.getLength() && source.getCharacters().charAt(depth) == '(') {
        depth++;
    }
    for (int i = 0; i < depth; i++) {
        b.beginSourceSection(i, source.getLength() - 2 * i);
        b.beginTag(StandardTags.ExpressionTag.class);
        b.beginIdentity();
    }
    b.emitLoadConstant(42);
    for (int i = 0; i < depth; i++) {
        b.endIdentity();
        b.endTag(StandardTags.ExpressionTag.class);
        b.endSourceSection();
    }
    b.endReturn();
    b.endTag(StandardTags.StatementTag.class);
    b.endSourceSection();
    b.endSource();
    b.endRoot();
}).getNode(0).getCallTarget();
```

```java
static final String DEEP = "((((((((((x))))))))))";

static Context context() {
    return Context.newBuilder("upstream-repro").option("sandbox.MaxASTDepth", "3").build();
}

// Runs and returns 42. Expected: cancelled, as below.
try (Context context = context()) {
    context.eval("upstream-repro", DEEP);
}

// With a debugger session stepping into expressions, the same program is refused:
// PolyglotException (isResourceExhausted): "AST depth limit of 3 nodes exceeded. AST depth: 12."
Context context = context();
DebuggerSession session = Debugger.find(context.getEngine()).startSession(event -> {
}, SourceElement.EXPRESSION);
session.suspendNextExecution();
context.eval("upstream-repro", DEEP);
```

The limit depends on which other instruments are attached, and a Bytecode DSL language is never
limited on its own. `checkAstDepth` could materialize the root's tags before the walk (for a
`BytecodeRootNode`, update its `BytecodeRootNodes` with a `BytecodeConfig` that includes the
language's provided tags), or measure the depth of the bytecode node's full tag tree instead of the
node tree.
````

## Continuation roots are never internal

**Found in** the errors' interop audit (`EmbeddingTest`, "Errors as Truffle
exceptions", under torture). **Test:** `UpstreamContinuationRootTest`.

**Upstream status** (checked 2026-11-18): still present on `master`, and
unreported (no issue or pull request found). On `master` the generated
`ContinuationRootNodeImpl` (`ContinuationRootNodeImplElement`) delegates
`getName`, `findBytecodeIndex`, `isCaptureFramesForTrace` and
`translateStackTraceElement` to its source root, but not `isInternal` or
`getSourceSection`. The issue text is ready to file.

A Bytecode DSL root that yields is resumed through its continuation root
(`ContinuationRootNode`, `ContinuationResult.continueWith`). That root says it
isn't internal even when its source root is: `RootNode.isInternal()` asks the
root's own source section, and a continuation root has none.

- **Expected:** a continuation root of an internal root is internal, as
  `getSourceRootNode()` is.
- **Actual:** `isInternal()` is false and `getSourceSection()` is null. Stack
  traces ask the frame's root (`DefaultBytecodeStackTraceElement.isInternal`,
  which `PolyglotException` uses to leave internal frames out), so a resumed
  frame of internal code shows in the guest stack trace, and in
  `getExceptionStackTrace` as not internal.
- **Our workaround:** an error unwinding through frames a prompt holds on the
  heap (a spill's, a continuation's) passes only through those of code that
  isn't internal (`PromptDriver.unwind`), and an error's source location skips
  a resumed frame whose source root is internal (`SchemeError.location`). A
  prelude frame (`map`, `for-each`) that is *running* resumed when an error
  passes through it still shows: under torture every frame does, so
  `EmbeddingTest.guestFrames` leaves frames of internal sources out there.
  `SchemeRootNode` can't translate the stack trace element itself: the
  Bytecode DSL in 25.5 generates `translateStackTraceElement` in the root, and
  fails to compile if the root declares it final.

### Issue text

````markdown
**Title:** Bytecode DSL: a continuation root isn't internal when its source root is

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; the generator is unchanged on `master`

The generated `ContinuationRootNodeImpl` delegates `getName`, `findBytecodeIndex` and
`translateStackTraceElement` to its source root, but not `isInternal`. `RootNode.isInternal()`
then asks the continuation root's own source section, which is null, and answers false. A frame
resumed from a continuation of internal code therefore shows in guest stack traces:
`DefaultBytecodeStackTraceElement.isInternal()` asks `element.getTarget().getRootNode()`, the
continuation root, and `PolyglotException.getPolyglotStackTrace()` keeps every frame that isn't
internal.

Reproducer: a root with `enableYield = true` built from an internal `Source`:

```java
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableYield = true)
public abstract class UpstreamYieldRoot extends RootNode implements BytecodeRootNode {
    protected UpstreamYieldRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Operation
    public static final class Identity {
        @Specialization
        static Object doObject(Object value) {
            return value;
        }
    }
}
```

```java
// In an entered context of UpstreamLanguage:
Source internal = Source.newBuilder("upstream-repro", "yield", "internal.txt").internal(true).build();
UpstreamYieldRoot root = UpstreamYieldRootGen.create(language, BytecodeConfig.WITH_SOURCE, b -> {
    b.beginRoot();
    b.beginSource(internal);
    b.beginSourceSection(0, internal.getLength());
    b.beginReturn();
    b.beginYield();
    b.emitLoadConstant(1);
    b.endYield();
    b.endReturn();
    b.endSourceSection();
    b.endSource();
    b.endRoot();
}).getNode(0);
root.isInternal();                                                // true

ContinuationResult yielded = (ContinuationResult) root.getCallTarget().call();
ContinuationRootNode continuation = yielded.getContinuationRootNode();
((RootNode) continuation.getSourceRootNode()).isInternal();       // true
continuation.isInternal();                                        // false; expected true
continuation.getSourceSection();                                  // null
```

`ContinuationRootNodeImpl` could override `isInternal()` (and `getSourceSection()`) to return its
source root's, as it does for `getName()`.
````

## An engine that closes as the JVM exits

**Found in** the logging task: another agent saw one launcher run (of 4, stdout
piped into `wc`, on `main`) print `java.lang.AssertionError: The log handler is
closed.` from `PolyglotEngineImpl.onVMShutdown`. **Test:** none: it is a race
between two threads; the reproducer below hits it in about half its runs at
the right delay.

**Upstream status** (checked 2026-11-18): still present on `master`, and
unreported (no issue or pull request found for "log handler is closed").
`Engine.EngineShutDownHook` and `PolyglotEngineImpl.onVMShutdown` are the
same on `master`.

Truffle's shutdown hook (`Engine.EngineShutDownHook`) copies the set of open
engines, then calls `onVMShutdown` on each, which flushes the engine's log
handler under the engine's lock. An engine that another thread closes in
between (`ensureClosed` closes the log handler and removes the engine from
the set, under the same lock) is still in the copy: the hook flushes its
closed handler, whose `checkClosed` throws `AssertionError("The log handler is
closed.")`, and the handler's `ErrorManager` prints it on standard error. Any
log level, or none: the default handler is a stream handler, and it is
flushed whether or not anything was logged.

- **Expected:** nothing printed; a closed engine has nothing to flush.
- **Actual:** `java.util.logging.ErrorManager: 2:` and the assertion's stack
  trace (`PolyglotLoggers$AbstractLogHandler.checkClosed`, from
  `StreamLogHandler.flush`, from `PolyglotEngineImpl.onVMShutdown`), with exit
  status 0.
- **Where we hit it:** the launcher's warm-up (design.md D17, M8-03) runs in
  a context of its own on a daemon thread, which closes it when the warm-up
  ends. A program that ends as the warm-up does exits while that context's
  engine closes. Measured: `RaceProbe` (below, against `main`'s jars) printed
  it in 1 of 6 runs with no delay before `System.exit` and 3 of 6 with 200
  microseconds, none at 1 ms or more; the launcher itself, in 96 runs of
  programs that last 50 to 600 ms, never (the window is a few microseconds
  wide, where the warm-up's close meets the exit).
- **Our workaround:** `SchemeMain` closes the warm-up's context under a lock,
  and once the program has run, the program's thread takes the lock (waiting
  for a close in progress) and marks the warm-up abandoned, so it is never
  closed after that: an engine still open when the JVM exits is flushed
  without complaint. Every other context the launcher makes is closed by the
  program's thread before it exits.

### Issue text

````markdown
**Title:** `onVMShutdown` flushes the log handler of an engine closed after the shutdown hook started: "AssertionError: The log handler is closed."

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; `Engine.EngineShutDownHook` and `PolyglotEngineImpl.onVMShutdown` are unchanged on `master`

`Engine.EngineShutDownHook` copies `ENGINES`, then calls `onVMShutdown` on each engine of the copy, which
flushes `logHandler` if it isn't null. When another thread closes one of those engines in between,
`ensureClosed` closes its `logHandler` (and removes the engine from `ENGINES`, too late for the copy),
and the hook's flush fails `AbstractLogHandler.checkClosed`, which the handler's `ErrorManager` prints:

```
java.util.logging.ErrorManager: 2:
java.lang.RuntimeException: java.lang.AssertionError: The log handler is closed.
	at org.graalvm.truffle/com.oracle.truffle.polyglot.PolyglotLoggers$AbstractLogHandler.checkClosed(PolyglotLoggers.java:310)
	at org.graalvm.truffle/com.oracle.truffle.polyglot.PolyglotLoggers$StreamLogHandler.flush(PolyglotLoggers.java:440)
	at org.graalvm.truffle/com.oracle.truffle.polyglot.PolyglotEngineImpl.onVMShutdown(PolyglotEngineImpl.java:2620)
	at org.graalvm.truffle/com.oracle.truffle.polyglot.PolyglotEngineDispatch.shutdown(PolyglotEngineDispatch.java:322)
	at org.graalvm.polyglot/org.graalvm.polyglot.Engine$EngineShutDownHook.run(Engine.java:2180)
	at java.base/java.lang.Thread.run(Thread.java:1474)
```

Reproducer (any language; run it a few times, with `args[0]` around 0 to 200 microseconds):

```java
public class RaceProbe {
    public static void main(String[] args) throws Exception {
        long delayNanos = Long.parseLong(args[0]) * 1000;
        CountDownLatch closing = new CountDownLatch(1);
        Thread thread = new Thread(() -> {
            Context context = Context.newBuilder(LANGUAGE).build();
            context.eval(LANGUAGE, PROGRAM);
            closing.countDown();
            context.close();
        });
        thread.setDaemon(true);
        thread.start();
        closing.await();
        long end = System.nanoTime() + delayNanos;
        while (System.nanoTime() < end) {
            Thread.onSpinWait();
        }
        System.exit(0); // the shutdown hook runs while the other thread closes its context's engine
    }
}
```

`onVMShutdown` could skip an engine that is closed (`closed` is set under the same lock, before the
handler is closed), or the handler's `flush` could do nothing once it is closed.
````

## Tools take a resumption for an entry

**Found in** #261's audit of the tools; reproduced without Scheme in M12-07.
**Test:** `UpstreamResumedEntriesTest`.

**Upstream status** (checked 2026-11-18): still present on `master`
(f452039e44): `CPUTracer.CounterNode` and the coverage tool's
`CountingCoverageNode` override `onEnter` only, and
`ExecutionEventNode.onResume` still calls `onEnter`. Unreported (no issue or
pull request found). The issue text is ready to file.

A Bytecode DSL root that yields reports `onYield` to every tag around the
yield, and `onResume` when it is resumed (`ExecutionEventNode`, since 24.0).
By default `onYield` calls `onReturnValue` and `onResume` calls `onEnter`, so
a tool that counts `onEnter` counts each resumption as one more entry.

- **Expected:** a root entered once, yielding once and resumed once, has a
  count of 1 in the CPU tracer and in the coverage tool, and so has the
  statement the yield is in.
- **Actual:** 2 each: the CPU tracer's JSON `count` of the root, and the
  coverage tool's (`--coverage.Count`) of the root and of its statement.
- **In Scheme:** a frame that spills to the heap ("Stack-depth spill" in
  design.md) is resumed once. `(down 300)`, a non-tail recursion of 301
  calls, run with `--scheme.SpillDepth=50`, counts 555 entries of `down`'s
  root and 555 executions of its one statement, in both tools; 301 without
  the spill. And since M13-09, each frame between a `raise` and the `guard`
  that catches it, which the guard ends by resuming it (design.md D13,
  "Ending a guard's frames for tools"), counts twice.
- **Our workaround:** none. docs/usage.md's tools table says so.

### Issue text

````markdown
**Title:** CPU tracer and coverage: a Bytecode DSL frame that yields and is resumed counts as two entries

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; unchanged on `master`

`ExecutionEventNode.onResume` calls `onEnter` by default, and `onYield` calls `onReturnValue`. The
CPU tracer's `CPUTracer.CounterNode` and the coverage tool's `CountingCoverageNode` override
`onEnter` only, so they count every resumption of a yielded frame as another entry of its root and
of the statement around the yield. For a generator that is fine if a resumption is meant as a call;
for a language that yields frames to move them off the Java stack (a deep recursion spilled to the
heap, a continuation's frames), every count of a frame that was ever suspended is too high.

Reproducer: a Bytecode DSL root, `enableYield = true, enableTagInstrumentation = true`, whose
program is one `StatementTag` around `return yield 1`:

```java
UpstreamTaggedYieldRoot root = UpstreamTaggedYieldRootGen.create(language, BytecodeConfig.WITH_SOURCE, b -> {
    b.beginSource(source);
    b.beginSourceSection(0, source.getLength());
    b.beginRoot();
    b.beginTag(StandardTags.StatementTag.class);
    b.beginReturn();
    b.beginYield();
    b.emitLoadConstant(1);
    b.endYield();
    b.endReturn();
    b.endTag(StandardTags.StatementTag.class);
    b.endRoot();
    b.endSourceSection();
    b.endSource();
}).getNode(0);
```

Run in a context built with `cputracer=true, cputracer.Output=json` (or `coverage=true,
coverage.Count=true, coverage.Output=json`):

```java
ContinuationResult yielded = (ContinuationResult) root.getCallTarget().call(); // yields 1
yielded.continueWith(2);                                                       // returns 2
// After close: the CPU tracer's JSON has "count": 2 for the root, and the coverage tool's
// "count": 2 for the root and for the statement. Expected: 1 each.
```

`CounterNode` and the coverage nodes could override `onResume` (and `onYield`) to do nothing, so
that a resumption is neither an entry nor a call.
````

## A breakpoint is hit again when its frame resumes

**Found in** M12-07: #261's "a step across a spill stops again at the
statement" was this breakpoint, not the step. **Test:**
`UpstreamResumedBreakpointTest`.

**Upstream status** (checked 2026-11-18): still present on `master`
(f452039e44): `Breakpoint.BreakpointBeforeNode` overrides `onEnter` only.
Unreported (no issue or pull request found). The issue text is ready to
file.

A line breakpoint's node overrides `onEnter` only, so `onResume`, which
calls `onEnter`, hits it again: a breakpoint on a statement that a frame
yields inside stops a second time when the frame is resumed, although the
frame goes on from the middle of the statement. The debugger's stepping
nodes handle the yield and the resumption (`SteppingNode.onYield`,
`SteppingStrategy.setYieldBreak` and `setYieldResume`), and stepping over
such a statement stops at the next one; the breakpoint doesn't.

- **Expected:** one hit, before the statement runs.
- **Actual:** two, the second as the frame resumes.
- **In Scheme:** a breakpoint on a statement whose call spills stops again
  when its frame comes back from the heap
  (`SteppingTest.aBreakpointIsHitAgainWhenItsFrameResumes`), and since
  M13-09, one on a statement whose raise a `guard` caught stops again as the
  guard ends its frame (design.md D13, "Ending a guard's frames for tools";
  `DebuggerTest.aBreakpointOnACaughtRaiseIsHitAgainAsItsFrameEnds`).
- **Our workaround:** none. docs/usage.md's tools table says so.

### Issue text

````markdown
**Title:** Debugger: a breakpoint is hit again when a Bytecode DSL frame resumes inside its statement

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; unchanged on `master`

`Breakpoint.BreakpointBeforeNode` overrides `onEnter` only, and `ExecutionEventNode.onResume` calls
`onEnter`, so when a frame yields inside a statement that has a breakpoint and is resumed, the
breakpoint is hit a second time, at a statement the frame isn't entering but continuing. Stepping
handles the resumption (`SteppingNode.onResume`, `SteppingStrategy.setYieldResume`): a step over
the statement stops at the next one. The breakpoint should do the same.

Reproducer: a Bytecode DSL root, `enableYield = true, enableTagInstrumentation = true`, whose
program is one `StatementTag` around `return yield 1` (built as in the root above, with its
`Source` from `Source.newBuilder(languageId, "return yield 1", "resumed.txt").build()`):

```java
try (DebuggerSession session = Debugger.find(context.getEngine()).startSession(event -> { })) {
    Breakpoint breakpoint = Breakpoint.newBuilder(source).lineIs(1).build();
    session.install(breakpoint);
    context.enter();
    UpstreamTaggedYieldRoot root = /* as above */;
    ContinuationResult yielded = (ContinuationResult) root.getCallTarget().call();
    breakpoint.getHitCount();  // 1
    yielded.continueWith(2);
    breakpoint.getHitCount();  // 2; expected 1
    context.leave();
}
```

`BreakpointBeforeNode` could override `onResume` to do nothing (and `BreakpointAfterNode` `onYield`,
which now calls `onReturnValue`, so an after-breakpoint is likely hit at a yield).
````

## A resumed frame returns to what resumed it

**Found in** #261's audit; M12-07. **Test:**
`SteppingTest.aStepOutOfAFrameResumedFromTheHeapStopsInThePrompt` (a Scheme
test of what we see, since this is a missing feature, not a bug).

**Upstream status** (checked 2026-11-18): no API on `master` (f452039e44)
for it, and no issue or pull request found. The issue text is ready to file
as a feature request.

To the debugger, a frame that yields and is resumed is a generator's: what
resumes it is its caller. `DebuggerSession.RootSteppingDepthNode` counts a
root's `onResume` as a call entry and its `onYield` as a return. For a
generator, that is right. For Scheme's frames spilled to the heap or
captured in a continuation, the root prompt resumes the pending frames one
after the other, each with the value of the one before: the frame a resumed
frame returns to is the next one the prompt resumes, which waits there for
its call's value.

- **Expected** (with a way for the language to say so): a step out of a
  resumed frame stops in the frame the prompt resumes next, after its call,
  as for a frame on the Java stack.
- **Actual:** the step stops in the prompt's frame, after its call of the
  resumed frame, with that frame's value. From there a step over or out
  runs to the end, since the next frame's resumption is a call from the
  prompt; a step into stops at the statement the next frame resumes in.
- **Our workaround:** none; docs/usage.md says to step into from the
  prompt. The prompt roots do report the pending frames, as asynchronous
  frames (`RootNode.findAsynchronousFrames`), so stacks show them.

### Issue text

````markdown
**Title:** Debugger: let a language say which frame a resumed frame returns to

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; unchanged on `master`

A Scheme on the Bytecode DSL moves frames off the Java stack by yielding them (a deep recursion is
spilled to the heap; a continuation's frames are captured), and a driver root resumes them later,
one after the other, innermost first: each resumed frame's return value is the value the next one
is resumed with. The driver root reports those pending frames through
`RootNode.findAsynchronousFrames`, so the debugger's stacks show the logical stack.

Stepping doesn't follow it. `DebuggerSession.RootSteppingDepthNode` counts a root's `onResume` as a
call entry and its `onYield` as a return, as for a generator, so a step out of a resumed frame stops
in the driver's frame (`notifyCallerReturn`, at the driver's root, since it has no instrumentable
call node), and the next frame's resumption is a call one level deeper than the step: a step over or
out from the driver never stops in it. A step into does.

Could a root say where a resumed frame returns, so that a step out or over that leaves a resumed
frame stops in the frame that is resumed next, as it would stop after a call returns? For example,
the debugger could take the driver's first asynchronous frame (`findAsynchronousFrames`) as the
returning frame's caller, and stop when that frame is resumed (`onResume`, matched with
`TruffleInstrument.Env.isSameFrame`) at its call node, after the call.
````

## A guard that can only fail is moved out of its loop

**Found in** M12-12. **Test:** `UpstreamHoistedNullGuardTest`. A bug in
Graal's compiler (the optimizing compiler of Truffle's runtime), not in
Truffle's API.

**Upstream status** (checked 2026-11-18): still present on `master`
(`SpeculativeGuardMovementPhase` at 5111498cce6e, the newest commit to touch
it, 2026-11-03), and unreported (no issue or pull request found for
`SpeculativeGuardMovement`; #7142, GR-47563, made the phase less aggressive
in 2023, but not for this). `earliestBlockForGuard` hoists a guard as far
out as its condition's earliest block allows, and a `LogicConstantNode`'s
earliest block is the start, so a guard whose condition is a constant
contradiction is moved to before the outermost loop. The issue text is
ready to file.

Graal compiles a cast (`checkcast`) of a value that no profile says is never
null, in a Truffle compilation, into a branch for null. A field read of the
cast value then needs a null check, which, on the branch for null, has the
constant `true` for its condition (a `GuardNode` that is certain to fail,
anchored in that branch). The branch never runs. But
`SpeculativeGuardMovementPhase` takes the constant for loop-invariant and
moves the guard out of the loop the branch is in, to before the loop, where
it fails the first time the compiled code gets there.

- **Expected:** a guard that can only fail stays where it is, in its branch
  (or the phase leaves guards with constant conditions alone).
- **Actual:** the compiled code deoptimizes (`NullCheckException`,
  `InvalidateReprofile`) and is invalidated as soon as it reaches the loop.
  The failed speculation keeps the recompilation from moving the guard, but
  the speculation log belongs to a call target, so every call target whose
  compilation has such a loop pays once: in ecraven's `parsing`, the
  trampoline's loop of tail calls inlined into each of the parser's large
  roots, 8 or 9 invalidations a run in the native launcher (1.0 to 1.6 s of
  recompilation each) and 7 or 8 null-check traps on the JVM (design.md
  D17, "The native launcher's steady state").
- **Our workaround:** the operations whose one specialization took a typed
  operand, which the DSL then casts (`BoxRef`, `BoxSet`, `LoadCaptured`,
  `PatchCaptured` in `SchemeRootNode`, `src/runtime/scheme/runtime/`), have
  a fallback, so the DSL tests the operand's type (`instanceof`, which is
  false for null) instead of casting it. The compiled code has no branch for
  null, and the fallback, which compiled code never reaches, throws
  `shouldNotReachHere`. `TrampolineLoopRecompilationTest` checks it in
  Scheme.

### Issue text

````markdown
**Title:** SpeculativeGuardMovementPhase moves a guard whose condition is a constant contradiction out of its loop, so the code always deoptimizes

**Version:** GraalVM CE 25.6.5.1 (JDK 25.0.5.1), Truffle 25.6.5.1, and 25.5.5.0.3; the phase is unchanged in this respect on `master` (5111498cce6e)

In a Truffle compilation, a `checkcast` of a value that no profile says is never null becomes a
branch for null, and a field read of the cast value then has, on that branch, a null-check
`GuardNode` whose condition is `LogicConstantNode` true (negated): it can only fail. The branch never
runs, so neither does the guard. But `SpeculativeGuardMovement.earliestBlockForGuard` computes the
condition's earliest block as the start block and hoists the guard above every loop around it, to
before the loop, where it fails the first time the compiled code gets there:

    Guard(LogicConstant true, NullCheckException, InvalidateReprofile, negated)
        before the phase: anchored at the Begin of the cast's null branch, inside the loop
        after the phase:  anchored before the loop, speculation GuardMovement@<loop>

The failed speculation then keeps the recompilation from moving it, but the speculation log is the
call target's, so each call target with such a loop deoptimizes and is recompiled once.

Reproducer (a RootNode of any language, run with `engine.BackgroundCompilation=false`,
`engine.MultiTier=false`, `engine.SingleTierCompilationThreshold=100`, `engine.TraceCompilation=true`):

```java
static final class Cell {
    Object value;
    Cell(Object value) { this.value = value; }
}

static final class CellLoopRoot extends RootNode {
    CellLoopRoot(TruffleLanguage<?> language) { super(language); }

    @Override
    public Object execute(VirtualFrame frame) {
        Object[] cells = (Object[]) frame.getArguments()[0];
        int n = (Integer) frame.getArguments()[1];
        int found = 0;
        for (int i = 0; i < n; i++) {
            Object value = ((Cell) cells[0]).value;   // cells[0] is never null
            if (value != null) {
                found++;
            }
        }
        return found;
    }
}

CallTarget target = new CellLoopRoot(language).getCallTarget();
Object[] cells = {new Cell("value")};
for (int i = 0; i < 1000; i++) {
    target.call(cells, 10);
}
// The log: "opt done" for the root, then "opt deopt ... Invalidated true" at the next call, and
// a second "opt done". With -Djdk.graal.SpeculativeGuardMovement=false, or with
// `cells[0] instanceof Cell c ? c.value : null` in the loop, the first compilation stays.
```

The phase could leave a guard alone when its condition is a constant (it is an unconditional
deoptimization at its anchor), or a guard whose anchor's block is never reached in the profile.
````

## Tags the language doesn't provide

**Found in** #80 (every debugger session's `DebuggerTags.AlwaysHalt`
breakpoint, on Truffle 25.5) and M13-14 (#320, a test instrument's
`WriteVariableTag` before the language provided it). **Test:**
`UpstreamUnprovidedTagTest`.

**Upstream status** (checked 2026-11-26): still present on `master`
(73f49a944eff, 2026-11-26), and unreported (no issue or pull request found
for "not provided by language", "Invalid tag specified" or
`prepareForInstrumentation`). The generated override,
[`createPrepareForInstrumentation`](https://github.com/oracle/graal/blob/73f49a944effcb2922a90bc51218fc4727ec6d1f/truffle/src/com.oracle.truffle.dsl.processor/src/com/oracle/truffle/dsl/processor/bytecode/generator/BytecodeRootNodeElement.java#L1876-L1898),
still adds every tag it is given, and the instrumentation handler's
[`preVisit`](https://github.com/oracle/graal/blob/73f49a944effcb2922a90bc51218fc4727ec6d1f/truffle/src/com.oracle.truffle.api.instrumentation/src/com/oracle/truffle/api/instrumentation/InstrumentationHandler.java#L2122-L2128)
still gives it every tag the bindings name. The issue text is ready to file.

An instrument whose filter names a tag the language doesn't provide
(`StandardTags.TryBlockTag` for `UpstreamLanguage`, and for Scheme) fails
every Bytecode DSL root it visits, so `Context.eval` fails. So does a filter
that names such a tag alongside one the language provides.

- **Expected:** what Truffle's documentation promises for such a filter. A
  filter `tagIs(tags)` is *"a filter for all source sections that are tagged
  with one of the given tags"* (`SourceSectionFilter.Builder.tagIs`), and
  only a provided tag can tag a node: *"In order for a Truffle language to
  support a particular tag, the tag must also be marked as provided by the
  language"* (`InstrumentableNode.hasTag`), and `Instrumenter.queryTags`
  returns an empty set for a tag that *"was not provided by the language"*.
  So the filter matches no node of the language, and the program runs. The
  handler's own check, `hasTagImpl`, answers false for a tag the language
  doesn't provide without asking the node, and an AST interpreter's
  `materializeInstrumentableNodes`, given the same tags, materializes only
  those it knows. `RootNode.prepareForInstrumentation`'s documentation
  doesn't say which tags it is given.
- **Actual:** `Context.eval` throws a `PolyglotException`, *"Invalid tag
  specified. Tag 'com.oracle.truffle.api.instrumentation.StandardTags$TryBlockTag'
  not provided by language 'scheme.test.upstream.UpstreamLanguage'."* (an
  `IllegalArgumentException`). With only tags the language provides (the
  test's control case), the program runs and the listener enters the
  statement, and the expression in it.
- **Cause:** before it visits a root, the handler passes
  `prepareForInstrumentation` the union of the tags its bindings name
  (`materializeLimitedTags`), not only those the root's language provides.
  The Bytecode DSL's generated override adds each to a
  `BytecodeConfig.Builder`, and the generated encoder (`getTagMask`,
  `BytecodeConfigEncoderImplElement`) throws for any tag that isn't in the
  language's `@ProvidedTags`. The union is the engine's, so an instrument
  that names one language's own tag would fail the roots of every Bytecode
  DSL language in the engine.
- **Our workaround:** `SchemeLanguage` provides the tags the tools we know
  of name: `DebuggerTags.AlwaysHalt`, which no node carries, since every
  debugger session (DAP, the Chrome inspector) installs an `AlwaysHalt`
  breakpoint, and, since M13-14, `ReadVariableTag` and `WriteVariableTag`,
  which it also tags (design.md D13). `UpstreamLanguage` provides
  `AlwaysHalt` for the same reason. A tool whose filter names another tag
  Scheme doesn't provide (`TryBlockTag`, `DeclarationTag`, another
  language's own) still fails every Scheme root it visits.

### Issue text

````markdown
**Title:** Bytecode DSL: an instrument whose filter names a tag the language doesn't provide makes every root fail ("Invalid tag specified")

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1), and 25.5.5.0.3; unchanged on `master` (73f49a944eff)

`SourceSectionFilter.Builder.tagIs` documents a filter "for all source sections that are tagged with
one of the given tags", and only a tag the language provides can tag a node
(`InstrumentableNode.hasTag`, `Instrumenter.queryTags`), so a filter that names a tag a language doesn't
provide should match none of its nodes, as in an AST interpreter. With a Bytecode DSL language, the
program fails instead: `InstrumentationHandler`'s visitor passes `prepareForInstrumentation` every tag
the bindings name (`materializeLimitedTags`), and the generated override adds each to a
`BytecodeConfig.Builder`, whose generated encoder (`getTagMask`) throws `IllegalArgumentException` for a
tag that isn't in the language's `@ProvidedTags`. A filter that also names a provided tag fails too.

Reproducer: a Bytecode DSL language with tag instrumentation that provides `RootTag`, `RootBodyTag`,
`StatementTag` and `ExpressionTag` (not `TryBlockTag`), whose program is a statement that returns 42:

```java
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableTagInstrumentation = true)
public abstract class UpstreamRoot extends RootNode implements BytecodeRootNode {
    protected UpstreamRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Operation
    public static final class Identity {
        @Specialization
        static Object doObject(Object value) {
            return value;
        }
    }
}
```

```java
// UpstreamLanguage's parse:
Source source = request.getSource();
return UpstreamRootGen.create(this, BytecodeConfig.WITH_SOURCE, b -> {
    b.beginRoot();
    b.beginSource(source);
    b.beginSourceSection(0, source.getLength());
    b.beginTag(StandardTags.StatementTag.class);
    b.beginReturn();
    b.emitLoadConstant(42);
    b.endReturn();
    b.endTag(StandardTags.StatementTag.class);
    b.endSourceSection();
    b.endSource();
    b.endRoot();
}).getNode(0).getCallTarget();
```

```java
// An instrument (registered with services = TagInstrument.class) that attaches a listener for the
// tags it is given:
public EventBinding<?> attach(Class<?>... tags) {
    SourceSectionFilter filter = SourceSectionFilter.newBuilder().tagIs(tags).build();
    return env.getInstrumenter().attachExecutionEventListener(filter, new ExecutionEventListener() {
        public void onEnter(EventContext context, VirtualFrame frame) {
        }

        public void onReturnValue(EventContext context, VirtualFrame frame, Object result) {
        }

        public void onReturnExceptional(EventContext context, VirtualFrame frame, Throwable exception) {
        }
    });
}
```

```java
try (Context context = Context.create("upstream-repro")) {
    context.getEngine().getInstruments().get(TagInstrument.ID).lookup(TagInstrument.class).attach(StandardTags.TryBlockTag.class);
    // Expected: 42, the listener entering nothing. Actual: PolyglotException,
    // "java.lang.IllegalArgumentException: Invalid tag specified. Tag
    // 'com.oracle.truffle.api.instrumentation.StandardTags$TryBlockTag' not provided by language
    // 'scheme.test.upstream.UpstreamLanguage'."
    context.eval("upstream-repro", "x");
}
// The same with attach(StatementTag.class, TryBlockTag.class). With attach(StatementTag.class),
// the program returns 42 and the listener enters the statement.
```

Since the tags passed are the union of every binding's, one instrument that names a language-specific
tag would break every Bytecode DSL language in the engine, and a language has to provide tags it
never uses (`DebuggerTags.AlwaysHalt`, which every debugger session's breakpoint names) only so that
it doesn't fail. The generated `prepareForInstrumentation` could skip the tags its language doesn't
provide, or the handler could pass only the provided tags of the root's language, which `preVisit`
already looks up (`getProvidedTags(root)`).
````

## A context exit's stack trace is the Java stack's

**Found in** M14-03 (#283's follow-up), on 25.6.5.1. **Test:**
`UpstreamExitStackTraceTest` (a missing feature, not a bug).

**Upstream status** (checked 2026-11-26): unchanged on `master`
(b85ed75979), and no issue or pull request found. There,
[`TruffleStackTrace.innerAddStackFrameSlow`](https://github.com/oracle/graal/blob/b85ed7599798aad46cd2a89a7f02dc1c92203542/truffle/src/com.oracle.truffle.api/src/com/oracle/truffle/api/TruffleStackTrace.java#L386-L397)
fills in the whole trace of a throwable that isn't an
`AbstractTruffleException` the first time it leaves a call target, by
walking the stack (`addFramesByStackWalking`, which doesn't ask for
asynchronous frames), and `fillIn` returns that trace from then on. The
issue text is ready to file as a feature request.

A guest exception records each call target it leaves, lazily, so a language
that keeps frames off the Java stack can add them to the trace by throwing
the exception through their call targets: our prompts do, for the frames a
spill or a continuation moved to the heap (`PromptDriver.unwind`). The
exception `TruffleContext.closeExited` throws is Truffle's own
(`PolyglotContextImpl.ExitException`, a `ThreadDeath`): the first call
target it leaves walks the Java stack for its trace, and the call targets it
leaves after that add nothing. So an exit has only the frames on the Java
stack when it was thrown, and `PolyglotException.getPolyglotStackTrace()`
for it leaves out the frames a prompt holds on the heap.

- **Expected** (with a way for the language to do it): an exit's trace has
  the frames it is thrown through, as a guest exception's has.
- **Actual:** `UpstreamExitStackTraceTest` throws each through a call target
  as it unwinds: a guest exception's frames are `leaf, rethrow, middle`, an
  exit's `leaf, middle`. In Scheme, the trace of
  `(define (run n) (list (exit n)))` called from the program is
  `run 2, <program> 3, <prompt> 1`, but under torture, where `run`'s frame
  and the program's wait on the heap, it is `exit ?, <prompt> 1` (the
  prelude's `exit`, running resumed, then the prompt), where an error's
  trace has `run` and `<program>`. A spill's pending frames are missing the
  same way.
- **Our workaround:** none for the trace: design.md D8 ("`exit` and
  `emergency-exit` are Truffle's") says why a language can't put the frames
  there itself, and `EmbeddingTest.exitsAreLocatedAtTheProgramsCall` asserts
  each mode's trace, the torture modes' without the pending frames. The
  exit's source location, which is the node the language gives
  `closeExited`, does include them: `SchemeError.locate` reads the prompt's
  pending frames.

### Issue text

````markdown
**Title:** Let a language add frames to a context exit's stack trace, as to a guest exception's

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1); unchanged on `master`

A language whose frames can wait off the Java stack (a Scheme on the Bytecode DSL spills a deep
recursion's frames to the heap and resumes them from a driver root; `RootNode.findAsynchronousFrames`
reports them to tools) puts them in a guest exception's stack trace by throwing the exception
through their call targets as it leaves the driver: an `AbstractTruffleException` records each
call target it leaves (`TruffleStackTrace.addStackFrameInfo`), and the stack is walked only for
the frames left when the trace is filled in.

The exception `TruffleContext.closeExited` throws can't get them. It isn't an
`AbstractTruffleException`, so the first call target it leaves fills in its whole trace by walking
the Java stack (`innerAddStackFrameSlow` calls `fillIn`), and the call targets it leaves after that
add nothing. `PolyglotException.getPolyglotStackTrace()` of an exit therefore has only the frames
that were on the Java stack, where the same program's error has them all.

Reproducer, in an entered context of any language (`env` is its `TruffleLanguage.Env`): three
plain roots, `leaf` (which throws), `rethrow` (which throws its argument) and `middle`:

```java
// leaf, for the exit:           env.getContext().closeExited(this, 3);
// leaf, for the guest exception: throw new AbstractTruffleException("raised", this) {};
// rethrow:                       throw (its argument, unchecked);
// middle:
try {
    leaf.call(this);
} catch (Throwable t) {
    try {
        rethrow.call(this, t);   // throws t back, as a language unwinds through a pending frame
    } catch (Throwable again) {
        if (again != t) throw again;
    }
    throw t;
}

// The names of TruffleStackTrace.getStackTrace(t)'s roots, with t what middle.call() threw:
//   the guest exception: [leaf, rethrow, middle]
//   the exit:            [leaf, middle]; expected [leaf, rethrow, middle]
```

Either of these would do: record an exit's frames lazily as a guest exception's are (walking the
stack only for the frames left when the trace is asked for), or have the stack walk that fills in a
trace include each root's asynchronous frames (`findAsynchronousFrames`) after its frame.
````

## On-stack replacement that splits a call, with synchronous compilation

**Found in** M14-12, by the fuzzer's compile mode (tests/fuzz/README.md,
"Campaigns"). **Test:** `UpstreamOsrSplitDeadlockTest`.

**Upstream status** (checked 2026-12-07): fixed on `master`, not in a
release yet. 25.6 moved splitting from the interpreter's calls to the
preparation of a compilation (9c47342e4b8a, "Defer splitting until
compilation preparation"), which is where this deadlock is;
[oracle/graal#15092](https://github.com/oracle/graal/pull/15092) (GR-79412,
"Restore interpreter-triggered splitting", 9789b8f81bbf, merged 2026-11-18)
moved it back. `OptimizedOSRLoopNode.compileLoop` still compiles inside
`atomic` on `master`, so a compilation preparation that took the root's lock
would deadlock it again. Nothing to file while the fix is on its way.

With `engine.BackgroundCompilation=false` (our compile modes: the unit,
conformance, diff and spec tests' `compile`, and `bazel run //:r7rs -- test
--compile` and `fuzz --mode compile`), a `LoopNode`'s on-stack replacement
deadlocks when its compilation splits a call in the loop's body.

- **Expected:** the loop is compiled and goes on, as it does with background
  compilation or without splitting (the test's control cases).
- **Actual:** the program hangs, with no CPU used:
  - the thread running the loop is in `OptimizedOSRLoopNode.compileLoop`,
    which compiles the loop inside `Node.atomic`, holding the loop's root's
    lock, and waits for the compilation
    (`OptimizedTruffleRuntime.finishCompilation` →
    `CompilationTask.awaitCompletion`);
  - the compiler thread, preparing that compilation
    (`OptimizedCallTarget.prepareForCompilation` →
    `TruffleSplittingStrategy.splitForCompilation`), splits the body's call
    (`doSplit` → `OptimizedDirectCallNode.installClonedCallTarget`), which
    takes the same lock with `Node.atomic`.
- **In Scheme:** the loop is a trampoline's (`scheme.runtime.Trampoline`, a
  `LoopNode`), running in the interpreter, as a resumed continuation's root
  does under `CompileImmediately`, when a procedure it calls has turned
  polymorphic and is called from more than one site. The fuzzer's compile
  campaign hung on about one file in 80 (33 of the first 2,625 files of 10
  programs); run again with the workaround, the first seven match
  chibi-scheme.
- **Our workaround:** the compile modes run without on-stack replacement
  (`-Dpolyglot.engine.OSR=false`: `bazel/junit.bzl`, `Launch.COMPILE_VM_ARGS`
  in tests/driver, `harness.COMPILE_VM_ARGS`). A loop there runs in the
  interpreter until its root is compiled, which `CompileImmediately` does at
  its next call. The tests that check an OSR compilation set `engine.OSR`
  themselves, as they set the other options they need. Background
  compilation, the JIT mode's and every launcher's, is unaffected.

## A resumed frame's stack operands keep their old tags

**Found in** M14-12, by the fuzzer's compile mode (tests/fuzz/README.md,
"Campaigns"), on 25.6.5.1. **Test:** `UpstreamResumedOperandTest`.

**Upstream status** (checked 2026-12-07): still present on `master`
(8644eaea7767), and unreported (no issue or pull request found). Since
4416342e1e8a ("Reconcile local frame differences on continuation resume",
2026-05-01) a continuation root reconciles the resumed frame's locals with
the bytecode's cached local tags (`reconcileContinuationLocals`, generated
by `ContinuationRootNodeImplElement`); its stack operands below the resumed
value are copied as they are (`root.stackBase` to `sp - 1`), on 25.6.5.1
and on `master`. The issue text is ready to file.

With boxing elimination, the instruction that consumes a stack operand reads
it with the tag its producer is quickened to write (`FRAMES.expectLong`): an
operation quickened to `long` operands quickens the instructions that
produce them to write `long`s. A frame that yields while an operand waits on
its operand stack keeps the operand as it was written. If the consumer is
quickened after the frame yielded, the resumed frame's operand has the
other tag.

- **Expected:** the resumed frame runs on, as the interpreter does (it reads
  the value with `getValue` and goes on), and compiled code that meets such
  a frame isn't compiled the same way again.
- **Actual:** the consumer's `UnexpectedResultException` handler calls
  `transferToInterpreterAndInvalidate` and respecializes, which changes
  nothing: the value fits the specialization already active, and the
  quickening stays. Each such frame invalidates the compiled continuation
  root, which is compiled the same way again, until Graal gives up ("Deopt
  taken too many times", a permanent bailout, which
  `CompilationFailureAction=Throw` makes an error). In the test, a root
  `Add(1, Unbox(Yield(0)))` yields 3,000 times before `Add` has run, so each
  frame holds the `1` as an object; the frames are then resumed, and the
  first quickens `Add` and the constant to `long`. The continuation root is
  compiled 16 times, and the 17th fails. Resumed after one frame has run
  `Add` first (the control case), the frames hold a `long`, and it is
  compiled once.
- **In Scheme:** `(+ 1 (vector-ref (vector (f (- n 1))) 0))` in a recursion
  that captures a continuation at every level: every frame suspends before
  `+` has run, with the `1` on its operand stack, and `f`'s continuation
  root (`f(resume_bci=...)`) was compiled 16 times before Graal gave up.
  Seed 1002's programs 9000 to 9009 failed the fuzzer's compile mode so.
- **Our workaround:** no operand that an operation may read unboxed waits on
  the operand stack across a call that can suspend the frame: the compiler
  evaluates it into a local first, which the DSL does reconcile, or, if it
  is a constant or a variable that is never assigned, after the call
  (`CodeGenerator.heldOperands`, `src/compiler/scheme/compiler/`; design.md
  "Continuations", "A resumed frame's stack operands").
  `ResumedOperandRecompilationTest` checks it in Scheme.

### Issue text

````markdown
**Title:** Bytecode DSL: a resumed continuation's stack operands aren't reconciled with the bytecode's quickening, so its compiled code deoptimizes in a cycle

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1); unchanged on `master` (8644eaea7767)

With `boxingEliminationTypes`, an operation quickened to primitive operands reads them with the
tags it quickened their producers to write (`FRAMES.expectLong(frame, sp - 2)`). A frame that
yields while an operand waits on its operand stack keeps that operand with the tag it was written
with. 4416342e1e8a made the continuation root reconcile a resumed frame's locals with the cached
local tags (`reconcileContinuationLocals`), but the stack operands below the resumed value are
copied as they are. When the consumer has been quickened since the frame yielded, its
`UnexpectedResultException` path calls
`transferToInterpreterAndInvalidate` and respecializes, which changes nothing, since the value
fits the active specialization. The continuation root is recompiled the same way, and every such
frame invalidates it again, until Graal bails out with "Deopt taken too many times".

Reproducer: a root with yields and `long` boxing elimination:

```java
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableYield = true, boxingEliminationTypes = {long.class})
public abstract class UpstreamUnboxedYieldRoot extends RootNode implements BytecodeRootNode {
    protected UpstreamUnboxedYieldRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Operation
    public static final class Add {
        @Specialization
        static long doLong(long a, long b) {
            return a + b;
        }
    }

    @Operation
    public static final class Unbox {
        @Specialization
        static long doLong(Object value) {
            return (Long) value;
        }
    }
}
```

```java
// Options: engine.BackgroundCompilation=false, engine.MultiTier=false,
// engine.SingleTierCompilationThreshold=100, engine.TraceCompilation=true.
UpstreamUnboxedYieldRoot root = UpstreamUnboxedYieldRootGen.create(language, BytecodeConfig.DEFAULT, b -> {
    b.beginRoot();
    b.beginReturn();
    b.beginAdd();
    b.emitLoadConstant(1L);              // waits on the operand stack across the yield
    b.beginUnbox();
    b.beginYield();
    b.emitLoadConstant(0L);
    b.endYield();
    b.endUnbox();
    b.endAdd();
    b.endReturn();
    b.endRoot();
}).getNode(0);
List<ContinuationResult> suspended = new ArrayList<>();
for (int i = 0; i < 3000; i++) {
    suspended.add((ContinuationResult) root.getCallTarget().call());   // Add hasn't run: the 1 is an Object
}
for (ContinuationResult frame : suspended) {
    frame.continueWith(41L);   // the first resume quickens Add and the constant to long
}
// The continuation root is compiled 16 times, each invalidated by the next frame at
// FrameWithoutBoxing.expectLong in Add's quickened handler, and the 17th compilation fails:
// "Deopt taken too many times". With one frame yielded and resumed before the 3,000 yield,
// it is compiled once.
```

The continuation root could reconcile the stack operands as it does the locals, from the tags the
bytecode at the resume location expects, or a quickened instruction's slow path could, when it
finds a stack operand whose tag doesn't match although the value fits, repair the frame and go on
without invalidating the compiled code.
````

## A return-type profile set after its callee's compilation

**Found in** M14-12, by the fuzzer's compile mode (tests/fuzz/README.md,
"Campaigns"), on 25.6.5.1. **Test:** `UpstreamUncheckedReturnProfileTest`.

**Upstream status** (checked 2026-12-07): still present on `master`
(8644eaea7767), whose `OptimizedCallTarget.profileReturnValue`,
`specializeReturnProfile` and `injectReturnValueProfile` are 25.6.5.1's;
unreported (no issue or pull request found). The nearest is
[oracle/graal#12478](https://github.com/oracle/graal/pull/12478) (GR-71109,
in 25.6), which gives a target that throws with its profile unset an
invalid one, so that the native image's direct calls find it initialized;
a return is still profiled only in the interpreter. The issue text is ready
to file.

Truffle speculates on a call target's return type. The first value a call
returns in the interpreter sets the target's return-type profile to its
class, and a caller compiled afterwards casts what the target returns to
that class (`injectReturnValueProfile`: an exact, non-null unsafe cast). The
target's own code keeps the cast sound: when it returns a value of another
class, it invalidates the profile's assumption, and with it the callers'
code. But code compiled while the profile is unset doesn't profile at all
(`profileReturnValue`: "we only profile return values in the interpreter as
we don't want to deoptimize for immediate compiles"), and the profile is a
compilation-final field, so that code never will. A call that was running in
the interpreter before that compilation still sets the profile when it
returns, and nothing invalidates the code.

- **Expected:** a compiled caller's code treats what the target returns as
  what it is: either the target's code checks the profile, or a profile set
  after the target's compilation invalidates that code.
- **Actual:** the target's compiled code returns values of another class,
  and a caller compiled after the profile was set takes them for the
  profile's class: its `instanceof` folds, and a field read or a virtual
  call on the value would be on the wrong class. In the test, with
  `CompileImmediately`, a callee's first call leaves its compiled code
  (`transferToInterpreterAndInvalidate`), calls the callee again, which
  compiles it with the profile unset, and returns an `A` in the interpreter,
  which sets the profile; the callee's other calls return a `B`. A caller
  compiled afterwards, which doesn't inline the callee, answers that the `B`
  it got is an `A`. With `engine.ReturnTypeSpeculation=false` (the control
  case), it answers that it isn't.
- **In Scheme:** a target is compiled with its profile unset when it is
  compiled before any of its calls has returned in the interpreter, which
  compiling immediately does to every target, and a call already running in
  the interpreter is one whose compiled code deoptimized. In the fuzzer's
  program (seed 1003, program 410), a `guard`'s prompt
  (`%call-with-prompt`) went on in the interpreter, a `guard` inside it
  compiled `%call-with-prompt` again, and the prompt then returned
  `call/cc`'s capture, which passed through it: the profile became
  `Capture`. A later `guard`'s `()` was then taken for a capture at a call
  site compiled afterwards, which suspended its frame into that capture,
  long completed: an internal error, "a capture's segments were added to
  after it was completed". A temporary check at every call site (not
  committed) found profiles out of date in every program compiled
  immediately, but compiled code's `instanceof` on a call's value
  disagreeing with its class only in that program: not over 40 of
  ecraven's programs, in the JIT or compiled immediately.
- **Our workaround:** the compile modes run without return-type speculation
  (`-Dpolyglot.engine.ReturnTypeSpeculation=false`: `bazel/junit.bzl`,
  `Launch.COMPILE_VM_ARGS` in tests/driver, `harness.COMPILE_VM_ARGS`;
  design.md "Calls and tail calls", "A return-type profile set after its
  callee's compilation"). In the JIT a target is compiled after hundreds of
  calls, of which those that returned in the interpreter set its profile
  first, and a first descent isn't compiled (M9-01); natively, installing a
  target's code initializes an unset profile to an invalid one
  (`SubstrateOptimizedCallTarget.onCodeInstalled`). `ReturnProfileTest` runs
  the fuzzer's program, reduced, in each mode.

### Issue text

````markdown
**Title:** A return-type profile set after its call target was compiled is never checked by that code, so a compiled caller's cast is unsound

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1); unchanged on `master` (8644eaea7767)

`OptimizedCallTarget.profileReturnValue` doesn't profile in compiled code while the return profile
is uninitialized ("we only profile return values in the interpreter as we don't want to
deoptimize for immediate compiles"), and `returnProfile` is `@CompilationFinal`: code compiled
before any call returned in the interpreter never checks the profile. A call that was already
running in the interpreter when the target was compiled (one whose compiled code deoptimized, then
called the target again, which compiled it) sets the profile when it returns
(`specializeReturnProfile` from `null`), and nothing invalidates the target's code. A caller
compiled after that casts the target's result to the profile's class (`injectReturnValueProfile`:
`unsafeCast(result, type, true, true, true)`) while the target's compiled code returns values of
another class unchecked: the caller's `instanceof` folds the wrong way, and its reads of the value
assume the wrong class.

Reproducer (options: `engine.CompileImmediately=true`, `engine.BackgroundCompilation=false`,
`compiler.Inlining=false`, so the call isn't inlined):

```java
static final class A {}
static final class B {}

static final class CalleeRoot extends RootNode {
    @CompilationFinal private boolean called;
    @Child private DirectCallNode self;

    CalleeRoot(TruffleLanguage<?> language) {
        super(language);
    }

    @Override
    public Object execute(VirtualFrame frame) {
        if (!called) {
            CompilerDirectives.transferToInterpreterAndInvalidate();
            called = true;
            self = insert(DirectCallNode.create(getCallTarget()));
            self.call();    // compiles the callee again: the profile is still uninitialized
            return new A(); // returns in the interpreter: the profile becomes A
        }
        return new B();     // compiled: never profiled
    }
}

static final class CallerRoot extends RootNode {
    @Child private DirectCallNode call;

    CallerRoot(TruffleLanguage<?> language, CallTarget callee) {
        super(language);
        this.call = DirectCallNode.create(callee);
    }

    @Override
    public Object execute(VirtualFrame frame) {
        Object value = call.call();
        return new Object[]{value instanceof A, value};
    }
}

CallTarget callee = new CalleeRoot(language).getCallTarget();
callee.call();   // an A
Object[] result = (Object[]) new CallerRoot(language, callee).getCallTarget().call();
// result[1] is a B, and result[0] is true: the compiled caller cast it to A.
// With engine.ReturnTypeSpeculation=false, result[0] is false.
```

Setting the profile from uninitialized could invalidate the target's installed code (or the
compiled code could check an uninitialized profile with an assumption of its own), so that code
compiled before the profile existed doesn't outlive it.
````

## A trapping null check of a compressed reference drops its speculation

**Found in** M15-03 (#370's follow-up), by `srfi_compile_244`, on
25.6.5.1. **Test:** `UpstreamUncompressedNullCheckTest`.

**Upstream status** (checked 2026-12-07): still present on `master`
(8644eaea7767), whose
[`NullCheckNode.tryUseUncompressedNullCheck`](https://github.com/oracle/graal/blob/8644eaea7767/compiler/src/jdk.graal.compiler/src/jdk/graal/compiler/nodes/extended/NullCheckNode.java)
is 25.6.5.1's (its last change, ec49d5031bf0, is from 2023); unreported (no
issue or pull request found for `tryUseUncompressedNullCheck`, or for a
null check's speculation). The issue text is ready to file.

`UseTrappingNullChecksPhase` turns a null check (an `If` on `IsNull`
whose null branch deoptimizes) into an implicit one: into the access that
follows it, if it reads or writes through the same reference, or else into
a `NullCheckNode`, made with the deoptimization's reason and speculation.
But `NullCheckNode.create`, when the reference is a compressed one that the
graph also uncompresses, makes a `NullCheckNode` of the uncompressed
address with neither (`new NullCheckNode(address)`). When it traps, HotSpot
deoptimizes with its default for an implicit exception (`null_check`,
`reinterpret`) and records no failed speculation. A null check whose
speculation is what keeps it from failing twice then fails after every
compilation: the one speculative guard movement makes when it moves a guard
out of a loop (`SpeculativeGuardMovementPhase`, `GuardMovement@<loop>`),
which a failure is meant to forbid for the next compilation.

- **Expected:** the trapping null check deoptimizes with its guard's reason
  and speculation, so a failed speculative move isn't made again: the code
  is invalidated once (as it is with `-XX:-UseCompressedOops`).
- **Actual:** every compilation moves the null check out of the loop again,
  and the code is invalidated by it every time, until Truffle's
  deoptimization cycle detection (`compiler.DeoptCycleDetectionThreshold`,
  15 compilations) fails the compilation: "Deopt taken too many times.
  Deopt Node: ...|NullCheck". In the test, a loop that stores in a cell, or
  else in another that is null, is invalidated after every compilation until
  then; with `-XX:-UseCompressedOops` once, and with
  `-Djdk.graal.SpeculativeGuardMovement=false` never.
- **In Scheme:** an `SString` is stored as Latin-1 bytes (`latin1`), or else
  as code points (`wide`), and `codePointAt` read `latin1 != null ?
  latin1[i] & 0xff : wide[i]`. In a procedure that runs `string-ref` in a
  Scheme loop, speculative guard movement moved the null check of `wide`,
  which only the other branch has, out of the loop and above the test of
  `latin1`, where it failed for every Latin-1 string (design.md
  "Representations chosen outside loops", M10-06's case). The next
  operation's read was of the string's length, not through `wide`, so the
  check became a `NullCheckNode` of `wide`, a compressed reference that the
  element's address uncompresses, and lost its speculation. Compiled at
  once, every call then deoptimized and recompiled the procedure, until a
  compilation failed (`srfi_compile_244`, a driver that scanned each
  line with `string-ref`; `StringLoopRecompilationTest` has it in 6 lines).
  In the JIT, the same cycle would leave such a procedure interpreted once
  its compilation fails. The IGV-free way to see it:
  `--vm.Djdk.graal.Dump=:1 --vm.Djdk.graal.PrintBackendCFG=true
  --vm.Djdk.graal.PrintGraph=Disable` writes each compilation's final
  schedule as text (`.cfg`), where the moved check is a `NullCheck` whose
  `deoptReasonAndAction` and `deoptSpeculation` are `[null]`, and
  `--vm.Djdk.graal.Log=SpeculativeGuardMovementPhase:4` with
  `--vm.Djdk.graal.MethodFilter=<root>` logs the move ("hoisting above
  ...|LoopBegin") in every compilation.
- **Our workaround:** `SString` tests `wide` for null where it reads it
  (`SString.wideCodePoints`, `src/runtime/scheme/runtime/value/`): a branch,
  whose other way is a throw that never happens rather than a
  deoptimization, so compiled code has no null check of `wide` to move.
  `codePointAt` (`string-ref`), `set` (`string-set!`) and `compare`
  (`string<?` and the others) read it that way.

### Issue text

````markdown
**Title:** NullCheckNode.create drops the deoptimization reason and speculation for a compressed reference, so a failed speculative guard movement repeats

**Version:** GraalVM CE 25.6.5.1 (JDK 25.0.5.1), Truffle 25.6.5.1; unchanged on `master` (8644eaea7767)

`UseTrappingNullChecksPhase.createImplicitNode` makes a `NullCheckNode` with the replaced
deoptimization's reason and action and its speculation (`NullCheckNode.create(value,
deoptReasonAndAction, deoptSpeculation)`). But when `value` is a compressed reference with an
`Uncompress` usage, `NullCheckNode.create` returns `tryUseUncompressedNullCheck(value)`, which is
`new NullCheckNode(address)`: no reason, no action, no speculation. When that check traps, HotSpot
deoptimizes with `null_check`/`reinterpret` and records no failed speculation.

So a guard that `SpeculativeGuardMovementPhase` moved out of a loop, with a `GuardMovement`
speculation, and that fails before the loop, is moved again by the recompilation, fails again,
and so on: the code is invalidated after every compilation until Truffle's deoptimization cycle
detection fails it ("Deopt taken too many times. Deopt Node: ...|NullCheck"). With
`-XX:-UseCompressedOops`, it is invalidated once, and the recompilation keeps the guard in the
loop.

Reproducer (a RootNode of any language, run with `engine.BackgroundCompilation=false`,
`engine.MultiTier=false`, `engine.SingleTierCompilationThreshold=100`, `engine.TraceCompilation=true`):

```java
static final class Cell {
    int count;
}

static final class Cells {
    final Cell first;
    final Cell second;

    Cells(Cell first, Cell second) {
        this.first = first;
        this.second = second;
    }
}

static final class CellsLoopRoot extends RootNode {
    CellsLoopRoot(TruffleLanguage<?> language) { super(language); }

    @Override
    public Object execute(VirtualFrame frame) {
        Cells cells = (Cells) frame.getArguments()[0];
        int n = (Integer) frame.getArguments()[1];
        // A hot loop, as a profiled one is.
        for (int i = 0; CompilerDirectives.injectBranchProbability(0.99, i < n); i++) {
            Cell first = cells.first;
            if (first != null && first.count >= 0) {
                first.count = i;
            } else {
                cells.second.count = i;   // never runs: second is null
            }
        }
        return n;
    }
}

CallTarget target = new CellsLoopRoot(language).getCallTarget();
Cells cells = new Cells(new Cell(), null);
for (int i = 0; i < 2000; i++) {
    target.call(cells, 10);
}
// The log: "opt done", then "opt deopt ... Invalidated true" at the next call, over and over, then
// "opt failed ... Deopt taken too many times. Deopt Node: ...|NullCheck". The trap is HotSpot's
// null_check at the loop's entry (-Xlog:deoptimization=debug). With -XX:-UseCompressedOops,
// one "opt deopt", then the second compilation stays.
```

`tryUseUncompressedNullCheck` could pass the reason and speculation on to the `NullCheckNode` it
makes, as the other path does.
````

## A deopt in an inlined level of a recursion, with synchronous compilation

**Found in** M15-10, by SRFI 116's `departures.scm` in the compile mode
(#401's follow-up), on 25.6.5.1. **Test:** `UpstreamRecursiveDeoptCycleTest`.

**Upstream status** (checked 2026-12-08): still present on `master`
(c870815bc7bc), whose deopt-cycle detection
(`TruffleForceDeoptSpeculationPhase`, last changed 2025-07-17) is 25.6.5.1's;
unreported. The nearest issues are
[oracle/graal#12286](https://github.com/oracle/graal/issues/12286) (a deopt
loop reported for `TruffleString`'s `EqualNode`) and
[oracle/graal#14745](https://github.com/oracle/graal/issues/14745) (a memory
trap's deopt cycle in GraalWasm), neither about recursion or synchronous
compilation. The issue text is ready to file.

With `engine.CompileImmediately=true` and `engine.BackgroundCompilation=false`
(our compile modes), Graal's deopt-cycle detection fails the compilation of a
recursive call target that inlines itself and leaves its compiled code once,
at an inlined level, the first time that level meets a profile.

- **Expected:** the target is compiled again, and the profile is set at the
  next level, in the interpreter: one deopt, not a cycle. That is what
  background compilation does (the target runs in the interpreter until it is
  compiled again), and what the detection's control case,
  `compiler.DeoptCycleDetectionAllowedRepeats=1`, lets happen.
- **Actual:** the compilation fails for good ("Deopt taken too many times";
  with `engine.CompilationFailureAction=Throw`, an error):
  - nothing the inner level ran before it left had a side effect, so its
    deopt's frame state is the outer level's, before its call, and the
    interpreter makes that call again;
  - the target's code was invalidated, so the call compiles it at once,
    synchronously, before the interpreter has reached the profile: the graph
    is the same as the one that deoptimized;
  - once the target has had `compiler.DeoptCycleDetectionThreshold`
    compilations (15), that compilation carries the detection's speculations,
    and the same deopt in the same graph has failed one: it bails out.
- **In Scheme:** a deep recursion meets a call site's spill check
  (`Call.doDirect`'s `checked` profile) first at its depth limit, and a
  non-tail recursion's base case's branch profile at its bottom, wherever
  those levels fall in its compiled code. `departures.scm` with `n` at
  100,000 failed 2 runs in 6 on the executors (`ifold-right`'s `recur`,
  compiled 8 to 22 times a run). The trap's frame state, in the failed
  compilation's backend graph, was the outer level's `Call.doDirect` after its
  `stackUse` store, before its call; a print in the spill check showed the
  interpreter never ran it. Entering the spill check's profiles behind a
  boundary first ended those repeats, but the base case's branch profile, the
  Bytecode DSL's own, then took the same path (design.md, "A deopt in an
  inlined level of a recursion, compiled at once, is taken for a cycle").
- **Our workaround:** the compile modes allow a deopt one repeat
  (`-Dpolyglot.compiler.DeoptCycleDetectionAllowedRepeats=1`: `bazel/junit.bzl`,
  `Launch.COMPILE_VM_ARGS` in tests/driver, `COMPILE_VM_ARGS` in
  `tests/harness/harness.py`). A cycle repeats without end, so it still fails,
  at its second repeat. `SpillRecompilationTest` runs two deep recursions with
  the detection from a target's third compilation. The JIT and the native
  launcher compile in the background and are unaffected.

### Issue text

````markdown
**Title:** Deopt cycle detection fails a recursive call target, compiled immediately and synchronously, that deoptimizes once in a level of itself it inlined

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1); the detection is unchanged on `master` (c870815bc7bc)

A call target that calls itself through a `DirectCallNode` is inlined into itself. When an inlined
level executes `transferToInterpreterAndInvalidate()` for the first time (a profile it hasn't
entered), and nothing that level executed before had a side effect, the deoptimization's frame
state is the outer level's, before its call. The interpreter executes that call again. With
`engine.CompileImmediately=true` and `engine.BackgroundCompilation=false`, the call compiles the
invalidated target synchronously before executing it, before the interpreter has reached the
profile: the new graph is the same as the one that deoptimized. Once the target has had
`compiler.DeoptCycleDetectionThreshold` compilations, `TruffleForceDeoptSpeculationPhase` finds
that deopt's speculation failed in that graph and the compilation bails out permanently ("Deopt
taken too many times. This could indicate a deopt cycle"). It isn't a cycle: the compiled code,
entered at the next level, would set the profile there in the interpreter, and the next
compilation would differ.

Reproducer (options: `engine.CompileImmediately=true`, `engine.BackgroundCompilation=false`,
`engine.OSR=false`, `compiler.DeoptCycleDetectionThreshold=0`, `engine.TraceCompilation=true`):

```java
static final class CountRoot extends RootNode {
    @CompilationFinal private boolean left;
    @Child private DirectCallNode self;
    private int calls;

    CountRoot(TruffleLanguage<?> language) {
        super(language);
    }

    void link() {
        self = insert(DirectCallNode.create(getCallTarget()));
    }

    @Override
    public Object execute(VirtualFrame frame) {
        int n = (Integer) frame.getArguments()[0];
        boolean leave = (Boolean) frame.getArguments()[1];
        if (n == 0) {
            if (leave && !left) {
                CompilerDirectives.transferToInterpreterAndInvalidate();
                left = true;
            }
            return 0;
        }
        calls++;   // a side effect: an inner level that deoptimizes goes on from here
        return (Integer) self.call(n - 1, leave) + 1;
    }
}

CountRoot root = new CountRoot(language);
root.link();
for (int i = 0; i < 5; i++) {
    root.getCallTarget().call(10, false);   // compiled, until its graphs settle
}
root.getCallTarget().call(10, true);
// The log has "opt failed ... Deopt taken too many times". With
// compiler.DeoptCycleDetectionAllowedRepeats=1, the target is compiled again and nothing fails.
```

The detection could leave out a deopt whose frame state is in an outer inlined level, before a
call of the compilation's own target, or the call could run the target in the interpreter once
before compiling it again, when its code was invalidated by a deopt in that same call.
````

## An argument type only compiled code passes

**Found in** M14-12, by the fuzzer's compile mode (seed 1005, program 5930;
design.md, "An argument profile only compiled code meets can cycle"); reached
by a test in M15-10, SRFI 153's `oset-tests.scm` (#419), on 25.6.5.1.
**Test:** `UpstreamUnprofiledArgumentTest`.

**Upstream status** (checked 2026-12-08): still present on `master`
(c870815bc7bc), whose `OptimizedCallTarget.profileArguments` and
`callInlined` are 25.6.5.1's; unreported (no issue or pull request found).
The issue text is ready to file.

Truffle speculates on a call target's argument types. A call that isn't
inlined checks its arguments against the target's profile
(`callDirect` → `profileArguments`), and on a type the profile hasn't seen
transfers to the interpreter and invalidates the caller's code, expecting the
interpreter to make the call again and widen the profile. An inlined call
doesn't profile at all (`callInlined`, "as it is estimated redundant").

- **Expected:** after the trap, the target's profile takes the new type, and
  the caller, compiled again, passes it without a trap.
- **Actual:** when the call is in a level the caller inlined, and nothing that
  level ran before the call had a side effect, the trap's frame state is an
  outer level's, before its call of that level. The interpreter makes that
  call again, into the callee's own compiled code, where the target is inlined
  and its arguments aren't profiled. The profile never takes the type, each
  compilation of the caller takes the same trap, and Graal gives up ("Deopt
  taken too many times"), with a repeat allowed too
  (`compiler.DeoptCycleDetectionAllowedRepeats=1`). In the test, `outer`
  inlines `inner`, whose call of `outer` isn't inlined
  (`compiler.InliningRecursionDepth=0`); `inner` inlines `outer`. `inner`
  passes `outer` a string, which only its compiled code makes: `outer` is
  compiled 3 times into the same graph, then fails. With
  `engine.ArgumentTypeSpeculation=false` (the control case), nothing fails.
- **In Scheme:** a type a procedure is first passed in compiled code, at a
  call the compilation doesn't inline (an inlining budget, or a recursion,
  ends inlining there). In the fuzzer's program, `call-with-values` inlined
  `raise-continuable`, whose call of `%with-handlers` passed `()` where its
  profile held a pair. In SRFI 153's test, the `(chibi test)` shim's
  `run-test`, compiled at once, gave up after 73 or 74 of the file's 131
  tests, at the argument check of a call inlined into it through a
  trampoline's tail call (`oset=?`, SRFI 146's walks, SRFI 128's `=?` and
  `<?`).
- **Our workaround:** the compile modes run without argument type speculation
  (`-Dpolyglot.engine.ArgumentTypeSpeculation=false`, where they set
  `engine.OSR=false`; design.md, "An argument profile only compiled code meets
  can cycle"). With it, `oset-tests.scm` runs to its end compiled. The JIT
  and the launchers keep it: a target is compiled there after its calls have
  run in the interpreter, which profiles the types first.

### Issue text

````markdown
**Title:** An argument type passed only from compiled code is never profiled when the trap's frame state is before an inlined call, and the caller deoptimizes on it after every compilation

**Version:** Truffle 25.6.5.1 (GraalVM CE 25.6.5.1, JDK 25.0.5.1); unchanged on `master` (c870815bc7bc)

`OptimizedCallTarget.profileArguments` transfers to the interpreter and invalidates the caller's
code when compiled code passes a type the target's argument profile hasn't seen. It relies on the
interpreter making the call again and widening the profile there. The trap's frame state is the
last side effect's. When the call is in a level the caller inlined, and that level had none before
the call, the interpreter goes on in an outer level, before its call of the inlined one. That call
runs the callee's own compiled code. If the target is inlined there, its arguments aren't profiled
(`callInlined`), so the profile never takes the type. The caller is compiled again into the same
graph and takes the same trap, every time: "Deopt taken too many times", even with
`compiler.DeoptCycleDetectionAllowedRepeats=1`.

Reproducer (options: `engine.CompileImmediately=true`, `engine.BackgroundCompilation=false`,
`compiler.InliningRecursionDepth=0`, `compiler.DeoptCycleDetectionThreshold=0`,
`engine.TraceCompilation=true`):

```java
static final class OuterRoot extends RootNode {
    @Child DirectCallNode inner;

    OuterRoot(TruffleLanguage<?> language) {
        super(language);
    }

    @Override
    public Object execute(VirtualFrame frame) {
        Object[] arguments = frame.getArguments();
        return inner.call(arguments[0], arguments[1]);
    }
}

static final class InnerRoot extends RootNode {
    @Child DirectCallNode outer;

    InnerRoot(TruffleLanguage<?> language) {
        super(language);
    }

    @Override
    public Object execute(VirtualFrame frame) {
        Object[] arguments = frame.getArguments();
        int n = (Integer) arguments[0];
        Object v = arguments[1];
        if (n == 0) {
            return v;
        }
        return outer.call(n - 1, v instanceof Integer i && i < 0 ? "negative" : v);
    }
}

OuterRoot outer = new OuterRoot(language);
InnerRoot inner = new InnerRoot(language);
outer.inner = outer.insert(DirectCallNode.create(inner.getCallTarget()));
inner.outer = inner.insert(DirectCallNode.create(outer.getCallTarget()));
inner.getCallTarget().call(0, "s");     // inner's profile sees a string
for (int i = 0; i < 5; i++) {
    outer.getCallTarget().call(1, 5);   // outer's sees integers
}
for (int i = 0; i < 10; i++) {
    outer.getCallTarget().call(1, -5);  // outer's compiled code passes outer a string
}
// The log has "opt failed ... outer ... Deopt taken too many times".
// With engine.ArgumentTypeSpeculation=false, nothing fails.
```

The trap could widen the profile before it transfers to the interpreter (behind a boundary,
whose state is then the call's own level), or `callInlined` could profile a target's arguments
when the target has a profile.
````
