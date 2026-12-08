package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

/**
 * M15-10: a deep recursion compiled at once isn't failed by Graal's deopt-cycle detection when it
 * leaves its compiled code at a level it inlined (design.md "A deopt in an inlined level of a
 * recursion, compiled at once, is taken for a cycle"). A recursion meets a call site's spill check
 * first at its depth limit, and its base case at its bottom, wherever those levels fall in its
 * compiled code. Where nothing the inner level ran had a side effect, the interpreter went on from
 * the outer level's call, which {@code CompileImmediately} compiled again at once, into the same
 * graph, before the interpreter had reached the profile: the detection took that for a cycle
 * ("Deopt taken too many times", SRFI 116's departures.scm, 2 runs in 6 on the executors;
 * docs/upstream.md, "A deopt in an inlined level of a recursion, with synchronous compilation").
 * The compile modes allow a deopt one repeat.
 *
 * <p>The context has the compile modes' options, and the detection starts at a target's 3rd
 * compilation, not its 15th. Without {@code compiler.DeoptCycleDetectionAllowedRepeats=1},
 * {@code count} failed at its base case.
 */
public class SpillRecompilationTest {

    private static final String SCHEME = "scheme";

    /** The engine's log of compilations, from a context that compiles immediately. */
    private static String log(String program, long expected) throws IOException {
        Path log = Files.createTempFile("spill-recompilation", ".log");
        try {
            Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("log.file", log.toString()).out(new ByteArrayOutputStream());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
            builder.option("engine.OSR", "false").option("engine.ReturnTypeSpeculation", "false");
            builder.option("compiler.DeoptCycleDetectionThreshold", "3").option("compiler.DeoptCycleDetectionAllowedRepeats", "1");
            builder.option("engine.TraceCompilation", "true");
            Context context;
            try {
                context = builder.build();
            } catch (IllegalArgumentException e) {
                Assume.assumeNoException("no optimizing Truffle runtime", e);
                throw e;
            }
            try (context) {
                assertEquals(expected, context.eval(SCHEME, program).asLong());
            }
            return Files.readString(log);
        } finally {
            Files.delete(log);
        }
    }

    @Test
    public void aDeepRecursionOverRecords() throws IOException {
        String log = log("(define-record-type <kons> (kons a d) kons? (a kar) (d kdr))" +
                        "(define (build n) (let loop ((i 0) (acc '())) (if (= i n) acc (loop (+ i 1) (kons i acc)))))" +
                        "(define (kmap f l) (let recur ((l l)) (if (null? l) l (let ((tail (kdr l)) (x (f (kar l)))) (kons x (recur tail))))))" +
                        "(define (klen l) (let loop ((l l) (n 0)) (if (null? l) n (loop (kdr l) (+ n 1)))))" +
                        "(define long (build 100000))" +
                        "(let loop ((i 0) (total 0)) (if (= i 5) total (loop (+ i 1) (+ total (klen (kmap (lambda (x) (+ x 1)) long))))))",
                        500_000L);
        assertFalse(log, log.contains("opt fail"));
    }

    @Test
    public void aDeepRecursionOverPairs() throws IOException {
        String log = log("(define (count i) (if (= i 100000) 0 (+ 1 (count (+ i 1)))))" +
                        "(let loop ((i 0) (total 0)) (if (= i 5) total (loop (+ i 1) (+ total (count 0)))))",
                        500_000L);
        assertFalse(log, log.contains("opt fail"));
    }
}
