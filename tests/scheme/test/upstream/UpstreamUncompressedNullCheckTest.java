package scheme.test.upstream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

import com.oracle.truffle.api.CallTarget;
import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * Graal 25.6 bug: a trapping null check of a compressed reference drops its deoptimization's
 * speculation (docs/upstream.md, "A trapping null check of a compressed reference drops its
 * speculation"). {@code UseTrappingNullChecksPhase} turns a null check's guard into a
 * {@code NullCheckNode} with the guard's reason and speculation, but {@code NullCheckNode.create},
 * for a compressed reference that is also uncompressed, makes one of the uncompressed address with
 * neither. When it fails, HotSpot deoptimizes with its default reason and no failed speculation.
 * So a null check that speculative guard movement moved out of its loop, and that fails there, is
 * moved again by every recompilation: the code is invalidated and recompiled again and again, until
 * Truffle's deoptimization cycle detection makes its compilation fail ("Deopt taken too many
 * times"). Without compressed references ({@code -XX:-UseCompressedOops}) it is invalidated once.
 * Our workaround: {@code SString} tests its {@code wide} array for null where it reads it
 * ({@code SString.wideCodePoints}, scheme.runtime), so there is no guard to move.
 *
 * <p>Inverted, like every test in this package: it passes while the bug is there. When a Graal
 * upgrade fixes the bug, it fails; then {@code SString} may read {@code wide} untested again (its
 * guard would cost a call target one invalidation, as design.md "Representations chosen outside
 * loops" describes), and this test and its entry in docs/upstream.md go.
 */
public class UpstreamUncompressedNullCheckTest {

    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    private static final Pattern INVALIDATED = Pattern.compile("opt deopt\\s+engine=\\d+\\s+id=\\d+\\s+(\\S+)\\s+\\|Invalidated\\s+true\\|");

    /** A cell to store a number in. */
    static final class Cell {
        int count;
    }

    /** A cell, or else another: as SString stores Latin-1 bytes, or else code points. */
    static final class Cells {
        final Cell first;
        final Cell second;

        Cells(Cell first, Cell second) {
            this.first = first;
            this.second = second;
        }
    }

    /**
     * Stores {@code 0} to {@code n - 1} in a {@link Cells}' first cell, or else in its second: a
     * loop whose body tests the first cell and stores in it, or else stores in the second. With
     * {@code tested}, the body tests the second cell for null where it reads it, and a null is an
     * exception rather than a deoptimization.
     */
    static final class CellsLoopRoot extends RootNode {
        private final boolean tested;
        private final String name;

        CellsLoopRoot(TruffleLanguage<?> language, boolean tested) {
            super(language);
            this.tested = tested;
            this.name = tested ? "tested-cells-loop" : "cells-loop";
        }

        @Override
        public Object execute(VirtualFrame frame) {
            Cells cells = (Cells) frame.getArguments()[0];
            int n = (Integer) frame.getArguments()[1];
            // A loop that the compiler takes for a hot one, as it does a profiled loop (Scheme's
            // are): without a profile, it doesn't move a guard out of the loop.
            for (int i = 0; CompilerDirectives.injectBranchProbability(0.99, i < n); i++) {
                Cell first = cells.first;
                // A test of the count, which the loop writes, so that Graal doesn't unswitch the
                // loop on it. The second cell is only written, in the loop: no read of it follows
                // the moved null check, which would be its implicit null check and keep the
                // speculation.
                if (first != null && first.count >= 0) {
                    first.count = i;
                } else if (tested) {
                    second(cells).count = i;
                } else {
                    cells.second.count = i;
                }
            }
            return n;
        }

        private static Cell second(Cells cells) {
            Cell second = cells.second;
            if (second == null) {
                throw noSecond();
            }
            return second;
        }

        @TruffleBoundary
        private static IllegalStateException noSecond() {
            return new IllegalStateException("no second cell");
        }

        @Override
        public String getName() {
            return name;
        }

        @Override
        public String toString() {
            return name;
        }
    }

    /** The engine's log of compilations, running the loop 2,000 times. */
    private static String logRunning(boolean tested) throws IOException {
        Path log = Files.createTempFile("upstream-uncompressed-null-check", ".log");
        try {
            Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true).option("log.file", log.toString()).out(new ByteArrayOutputStream());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "false").option("engine.BackgroundCompilation", "false");
            builder.option("engine.MultiTier", "false").option("engine.SingleTierCompilationThreshold", "100");
            // The loop's argument types are speculated on, in every test mode (the compile modes
            // turn the speculation off: docs/upstream.md, "An argument type only compiled code passes").
            builder.option("engine.ArgumentTypeSpeculation", "true");
            // A failed compilation is logged, in every test mode (the compile modes throw).
            builder.option("engine.CompilationFailureAction", "Silent").option("engine.TraceCompilation", "true");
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
                    CallTarget target = new CellsLoopRoot(LANGUAGE.get(null), tested).getCallTarget();
                    Cells cells = new Cells(new Cell(), null);
                    for (int i = 0; i < 2000; i++) {
                        assertEquals(10, target.call(cells, 10));
                    }
                } finally {
                    context.leave();
                }
            }
            String output = Files.readString(log);
            assertTrue(output, output.contains("opt done"));
            return output;
        } finally {
            Files.delete(log);
        }
    }

    /** The names of the compilations {@code log} says were invalidated, one per line. */
    private static String invalidated(String log) {
        StringBuilder names = new StringBuilder();
        Matcher m = INVALIDATED.matcher(log);
        while (m.find()) {
            names.append(m.group(1)).append('\n');
        }
        return names.toString();
    }

    @Test
    public void aMovedNullCheckOfACompressedReferenceFailsAfterEveryRecompilation() throws IOException {
        // Expected: invalidated once, by the moved null check of the second cell, whose failed
        // speculation keeps the next compilation from moving it. Actual: invalidated by it after
        // every compilation (a compilation after 100 calls), until the deoptimization cycle
        // detection fails the compilation after the 15th.
        String log = logRunning(false);
        String invalidated = invalidated(log);
        assertTrue(log, invalidated.split("\n").length > 2);
        assertEquals(log, "cells-loop\n".repeat(invalidated.split("\n").length), invalidated);
        assertTrue(log, Pattern.compile("opt failed\\s+engine=\\d+\\s+id=\\d+\\s+cells-loop\\s.*Deopt taken too many times").matcher(log).find());
    }

    @Test
    public void theLoopIsNotInvalidatedWhenItTestsTheSecondCell() throws IOException {
        String log = logRunning(true);
        assertEquals(log, "", invalidated(log));
    }
}
