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
 * M15-10: a deep recursion compiled at once, which spills to the heap, isn't compiled again and
 * again the same way (design.md "Continuations", "The spill check's profiles"). A call site's spill
 * check is behind a branch profile that compiled code leaves, invalidating itself, the first time
 * the check is reached. Where the procedure had inlined itself, that left code of the inner level,
 * with nothing it had written since the outer level's call, so the interpreter went on from that
 * call: it called the procedure again, which {@code CompileImmediately} compiled again at once,
 * with the profile still not entered, before the interpreter ever reached the check. Each level
 * past the stack's limit did it again, until Graal gave up on the procedure ("Deopt taken too many
 * times", SRFI 116's departures.scm, 1 run in 3 on the executors). Compiled code now enters the
 * profile behind a boundary first.
 *
 * <p>Graal's deopt-cycle detection starts after 3 of a target's compilations, not 15.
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
            builder.option("compiler.DeoptCycleDetectionThreshold", "3");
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
