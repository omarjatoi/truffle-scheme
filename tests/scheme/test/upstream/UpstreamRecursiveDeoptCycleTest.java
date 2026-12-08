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

import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.CompilationFinal;
import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.DirectCallNode;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * Truffle 25.6 bug: with synchronous compilation at a target's first call, Graal's deopt-cycle
 * detection fails a recursive target that leaves compiled code once, in a level of itself it
 * inlined (docs/upstream.md, "A deopt in an inlined level of a recursion, with synchronous
 * compilation"). Nothing the inner level ran before it left had a side effect, so the interpreter
 * goes on from the outer level's state before its call, and makes that call again. The target's
 * code is invalid, so {@code CompileImmediately} compiles it again, synchronously, before the
 * interpreter has reached what made it leave: the graph is the same, and so is its deopt, which
 * the detection takes for a cycle ("Deopt taken too many times"). The interpreter would have set
 * the profile at the next level. SRFI 116's departures.scm failed so, 2 runs in 6, in the compile
 * mode on the executors: a deep recursion's spill check, reached first at an inlined level
 * (M15-10). Our workaround: the compile modes allow a deopt one repeat
 * ({@code compiler.DeoptCycleDetectionAllowedRepeats=1}).
 *
 * <p>{@code count(n, leave)} is {@code n}, non-tail-recursively, and leaves compiled code the first
 * time it reaches {@code count(0, true)}: a compilation-final profile, as a branch profile is. Each
 * level writes a field before its call. It is called first with {@code leave} false, until its
 * compilations' graphs have settled, as a Scheme procedure's had after its first 15; the detection
 * runs from a target's first compilation on, not its 15th. Ten levels put {@code count(0)} in an
 * inlined one. Inverted, like every test in this package: it passes while the bug is there. When a
 * Truffle upgrade fixes the bug, it fails; then remove this test and its entry in
 * docs/upstream.md, and the workaround may go.
 */
public class UpstreamRecursiveDeoptCycleTest {

    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    /** {@code count(n, leave)}: leaves compiled code at its first {@code count(0, true)}. */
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
            // A side effect: an inner level that leaves compiled code goes on from here.
            calls++;
            return (Integer) self.call(n - 1, leave) + 1;
        }

        @Override
        public String toString() {
            return "count";
        }
    }

    /** The engine's log of compilations, compiling at a target's first call, after {@code count(n, true)}. */
    private static String log(int n, int allowedRepeats) throws IOException {
        Path log = Files.createTempFile("recursive-deopt-cycle", ".log");
        try {
            Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true).option("log.file", log.toString());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
            builder.option("engine.OSR", "false").option("engine.TraceCompilation", "true");
            // A failed compilation is logged, not thrown, whatever the mode's JVM options say.
            builder.option("engine.CompilationFailureAction", "Silent");
            builder.option("compiler.DeoptCycleDetectionThreshold", "0");
            builder.option("compiler.DeoptCycleDetectionAllowedRepeats", Integer.toString(allowedRepeats));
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
                    CountRoot root = new CountRoot(LANGUAGE.get(null));
                    root.link();
                    // Compiled, and compiled again until its profiles have settled.
                    for (int i = 0; i < 5; i++) {
                        assertEquals(n, root.getCallTarget().call(n, false));
                    }
                    assertEquals(n, root.getCallTarget().call(n, true));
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
    public void aDeoptInAnInlinedLevelIsTakenForACycle() throws IOException {
        // Expected: count compiled again, its profile set at the next level. Actual: its
        // compilation fails, the deopt taken for a cycle.
        String log = log(10, 0);
        assertTrue(log, log.contains("Deopt taken too many times"));
    }

    @Test
    public void allowingItOneRepeatItIsNot() throws IOException {
        String log = log(10, 1);
        assertFalse(log, log.contains("opt fail"));
    }
}
