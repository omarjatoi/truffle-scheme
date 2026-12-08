package scheme.test.upstream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

import com.oracle.truffle.api.CallTarget;
import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.DirectCallNode;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * Truffle 25.6 bug: an argument type that only compiled code passes to a call target is never
 * profiled when the call's deopt goes on before an inlined call, which the interpreter makes again
 * into another target's compiled code (docs/upstream.md, "An argument type only compiled code
 * passes"). Each compilation of the caller then takes the same trap, until Graal gives up ("Deopt
 * taken too many times"), with a repeat allowed too. SRFI 153's oset-tests.scm, compiled at once,
 * gave up so after 73 of its tests, in the {@code (chibi test)} shim's {@code run-test} (M15-10).
 * Our workaround: the compile modes run without argument type speculation
 * ({@code engine.ArgumentTypeSpeculation=false}).
 *
 * <p>{@code outer(n, v)} calls {@code inner(n, v)}; {@code inner(n, v)} is {@code v} at 0, else
 * {@code outer(n - 1, v < 0 ? "negative" : v)}. In {@code outer}'s compilation, {@code inner} is
 * inlined and its call of {@code outer} isn't (a recursion, with recursive inlining off, as an
 * inlining budget would end it); in {@code inner}'s, {@code outer} is
 * inlined and its call of {@code inner} isn't. {@code inner}'s profile has seen a string, from a
 * call of it made first; {@code outer}'s only integers. A negative {@code v} makes {@code outer}'s
 * compiled code pass {@code outer} a string: its argument check fails. Nothing {@code inner} ran
 * had a side effect, so the interpreter goes on in {@code outer}, before its call of {@code inner},
 * which runs {@code inner}'s compiled code, where {@code outer} is inlined: nothing profiles that
 * call, and {@code outer} is compiled again the same way. Inverted, like every test in this
 * package: it passes while the bug is there. When a Truffle upgrade fixes the bug, it fails; then
 * remove this test and its entry in docs/upstream.md, and the workaround may go.
 */
public class UpstreamUnprofiledArgumentTest {

    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    /** {@code outer(n, v)}: {@code inner(n, v)}. */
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

        @Override
        public String toString() {
            return "outer";
        }
    }

    /** {@code inner(n, v)}: {@code v} at 0, else {@code outer(n - 1, v < 0 ? "negative" : v)}. */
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

        @Override
        public String toString() {
            return "inner";
        }
    }

    /** The engine's log of compilations, compiling at a target's first call, after the calls. */
    private static String log(boolean argumentTypeSpeculation) throws IOException {
        Path log = Files.createTempFile("unprofiled-argument", ".log");
        try {
            Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true).option("log.file", log.toString());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
            builder.option("engine.OSR", "false").option("engine.TraceCompilation", "true");
            // A failed compilation is logged, not thrown, whatever the mode's JVM options say.
            builder.option("engine.CompilationFailureAction", "Silent");
            builder.option("compiler.DeoptCycleDetectionThreshold", "0").option("compiler.DeoptCycleDetectionAllowedRepeats", "1");
            builder.option("engine.ArgumentTypeSpeculation", Boolean.toString(argumentTypeSpeculation));
            // A recursion isn't inlined: a call of a target already being inlined is a call.
            builder.option("compiler.InliningRecursionDepth", "0");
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
                    TruffleLanguage<?> language = LANGUAGE.get(null);
                    OuterRoot outer = new OuterRoot(language);
                    InnerRoot inner = new InnerRoot(language);
                    CallTarget outerTarget = outer.getCallTarget();
                    CallTarget innerTarget = inner.getCallTarget();
                    outer.inner = outer.insert(DirectCallNode.create(innerTarget));
                    inner.outer = inner.insert(DirectCallNode.create(outerTarget));
                    // inner's profile sees a string; outer's only integers.
                    assertEquals("s", innerTarget.call(0, "s"));
                    for (int i = 0; i < 5; i++) {
                        assertEquals(5, outerTarget.call(1, 5));
                    }
                    for (int i = 0; i < 10; i++) {
                        assertEquals("negative", outerTarget.call(1, -5));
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

    @Test
    public void anArgumentTypeOnlyCompiledCodePassesIsNeverProfiled() throws IOException {
        // Expected: outer's profile widens to the string, and outer is compiled again once.
        // Actual: every compilation takes the same trap, and Graal gives up, even with a repeat
        // allowed.
        String log = log(true);
        assertTrue(log, log.contains("Deopt taken too many times"));
    }

    @Test
    public void withoutArgumentTypeSpeculationNothingFails() throws IOException {
        String log = log(false);
        assertFalse(log, log.contains("opt fail"));
    }
}
