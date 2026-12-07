package scheme.test.upstream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.bytecode.BytecodeConfig;
import com.oracle.truffle.api.bytecode.ContinuationResult;

/**
 * Truffle 25.6 bug: a Bytecode DSL frame resumed from a yield keeps the operands it had on its
 * operand stack with the tags they were written with, and the root's bytecode, quickened since by
 * boxing elimination, may expect other tags there (docs/upstream.md, "A resumed frame's stack
 * operands keep their old tags"). The compiled continuation root then deoptimizes, and is
 * invalidated, on every such frame, and the interpreter, whose operation has nothing to
 * generalize, quickens it the same way again: a deoptimization cycle, which Graal ends with "Deopt
 * taken too many times". The DSL repairs a resumed frame's locals
 * ({@code reconcileContinuationLocals}), not its stack operands. The fuzzer's compile mode found it
 * (tests/fuzz/README.md, M14-12). Our workaround: no boxing-eliminated operand of an operation
 * waits on the operand stack across a call that can capture; the compiler keeps it in a local
 * (scheme.compiler's {@code CodeGenerator}, design.md "Continuations", "A resumed frame's stack operands").
 *
 * <p>The root is {@code Add(1, Unbox(Yield(0)))}. Inverted, like every test in this package: it
 * passes while the bug is there. When a Truffle upgrade fixes the bug, it fails; then remove this
 * test, its root and its entry in docs/upstream.md, and the workaround may go.
 */
public class UpstreamResumedOperandTest {

    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    private static final Pattern COMPILED = Pattern.compile("opt done\\s+engine=\\d+\\s+id=\\d+\\s+unboxed-yield\\(resume_bci=\\d+\\)\\s");

    /** How many frames suspend before any resumes: enough for the cycle to end the compilations. */
    private static final int FRAMES = 3000;

    /**
     * The engine's log of compilations, compiling synchronously after 100 calls, when {@link #FRAMES}
     * frames yield and are then resumed, with one frame yielded and resumed first if
     * {@code warmedUp}.
     */
    private static String log(boolean warmedUp) throws IOException {
        Path log = Files.createTempFile("upstream-resumed-operand", ".log");
        try {
            Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true).option("log.file", log.toString()).out(new ByteArrayOutputStream());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "false").option("engine.BackgroundCompilation", "false");
            builder.option("engine.MultiTier", "false").option("engine.SingleTierCompilationThreshold", "100");
            builder.option("engine.TraceCompilation", "true");
            // The failed compilation is logged, not thrown, also in the compile mode (bazel/junit.bzl).
            builder.option("engine.CompilationFailureAction", "Silent");
            Context context;
            try {
                context = builder.build();
            } catch (IllegalArgumentException e) {
                Assume.assumeNoException("no optimizing Truffle runtime", e);
                throw e;
            }
            try (context) {
                context.initialize(UpstreamLanguage.ID);
                context.enter();
                try {
                    UpstreamUnboxedYieldRoot root = UpstreamUnboxedYieldRootGen.create(LANGUAGE.get(null), BytecodeConfig.DEFAULT, b -> {
                        b.beginRoot();
                        b.beginReturn();
                        b.beginAdd();
                        b.emitLoadConstant(1L);
                        b.beginUnbox();
                        b.beginYield();
                        b.emitLoadConstant(0L);
                        b.endYield();
                        b.endUnbox();
                        b.endAdd();
                        b.endReturn();
                        b.endRoot();
                    }).getNode(0);
                    if (warmedUp) {
                        // The first resume quickens Add, and the constant with it, to long.
                        assertEquals(42L, ((ContinuationResult) root.getCallTarget().call()).continueWith(41L));
                    }
                    List<ContinuationResult> suspended = new ArrayList<>();
                    for (int i = 0; i < FRAMES; i++) {
                        suspended.add((ContinuationResult) root.getCallTarget().call());
                    }
                    for (ContinuationResult frame : suspended) {
                        assertEquals(42L, frame.continueWith(41L));
                    }
                } finally {
                    context.leave();
                }
            }
            return Files.readString(log);
        } finally {
            Files.delete(log);
        }
    }

    private static int compilations(String log) {
        int count = 0;
        Matcher m = COMPILED.matcher(log);
        while (m.find()) {
            count++;
        }
        return count;
    }

    @Test
    public void framesSuspendedBeforeTheQuickeningDeoptimizeTheirCompiledResumptionEachTime() throws IOException {
        // Expected: the continuation root is compiled once, or again once the frames' tags are
        // reconciled. Actual: each frame that yielded with the 1 boxed invalidates it, it is
        // compiled the same way each time, and Graal gives up.
        String log = log(false);
        assertTrue(log, compilations(log) > 5);
        assertTrue(log, log.contains("Deopt taken too many times"));
    }

    @Test
    public void framesSuspendedAfterTheQuickeningDoNot() throws IOException {
        String log = log(true);
        assertEquals(log, 1, compilations(log));
    }
}
