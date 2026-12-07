package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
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

/**
 * M14-12: a frame suspended with an operand on its operand stack that an operation may read
 * unboxed doesn't keep its compiled resumption deoptimizing (design.md "Continuations", "A resumed
 * frame's stack operands"). In {@code (+ 1 (vector-ref (vector (f (- n 1))) 0))}, the {@code 1}
 * waits on the operand stack while {@code f} runs. Every level of {@code f} below captures a
 * continuation, so each frame suspends before {@code +} has ever run, with the {@code 1} written
 * boxed; then {@code +} runs, and quickens to read both operands as {@code long}s. The Bytecode DSL
 * reconciles a resumed frame's locals with their quickened tags, not its stack operands, so each of
 * those frames deoptimized the compiled continuation root, which was compiled the same way again,
 * 16 times, until Graal gave up ("Deopt taken too many times", the fuzzer's compile mode, seed 1002,
 * docs/upstream.md "A resumed frame's stack operands keep their old tags"). The compiler now holds
 * such an operand in a local across the call.
 *
 * <p>The compiler runs synchronously, after 100 calls, at its last tier.
 */
public class ResumedOperandRecompilationTest {

    private static final String SCHEME = "scheme";

    private static final Pattern RESUMED_F = Pattern.compile("opt done\\s+engine=\\d+\\s+id=\\d+\\s+f\\(resume_bci=\\d+\\)\\s");

    /** {@code f}: {@code body} at each level, after a capture; {@code (f 0)} is 0. */
    private static String program(String body) {
        return "(define saved #f)" +
                        "(define (f n) (if (= n 0) 0 (begin (call/cc (lambda (k) (set! saved k) 0)) " + body + ")))" +
                        "(f 3000)";
    }

    /** The engine's log of compilations, from a context that compiles synchronously. */
    private static String log(String program, long expected) throws IOException {
        Path log = Files.createTempFile("resumed-operand", ".log");
        try {
            Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("log.file", log.toString()).out(new ByteArrayOutputStream());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "false").option("engine.BackgroundCompilation", "false");
            builder.option("engine.MultiTier", "false").option("engine.SingleTierCompilationThreshold", "100");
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

    /** How many times {@code f}'s continuation roots were compiled; none failed. */
    private static int resumedCompilations(String program, long expected) throws IOException {
        String log = log(program, expected);
        assertFalse(log, log.contains("opt fail"));
        int count = 0;
        Matcher m = RESUMED_F.matcher(log);
        while (m.find()) {
            count++;
        }
        assertTrue(log, count >= 1);
        assertTrue(log, count <= 3);
        return count;
    }

    @Test
    public void anAdditionsFirstOperandHeldAcrossACall() throws IOException {
        resumedCompilations(program("(+ 1 (vector-ref (vector (f (- n 1))) 0))"), 3000L);
    }

    @Test
    public void aComparisonsFirstOperandHeldAcrossACall() throws IOException {
        resumedCompilations(program("(if (< -1 (vector-ref (vector (f (- n 1))) 0)) n -5)"), 3000L);
    }

    @Test
    public void aVectorStoresIndexHeldAcrossACall() throws IOException {
        resumedCompilations(program("(let ((v (vector 0 0))) (vector-set! v 1 (vector-ref (vector (+ 1 (f (- n 1)))) 0)) (vector-ref v 1))"), 3000L);
    }

    @Test
    public void anOperandThatIsAnOperationHeldAcrossACall() throws IOException {
        // (vector-ref w 0) goes through a local; a constant or a variable is evaluated after the call.
        resumedCompilations(program("(let ((w (vector 1))) (+ (vector-ref w 0) (vector-ref (vector (f (- n 1))) 0)))"), 3000L);
    }

    @Test
    public void aVectorStoresIndexHeldAcrossTheCallOfItsValue() throws IOException {
        // vector-set! into a vector of objects reads its index unboxed, whatever its value comes from.
        resumedCompilations(program("(let ((v (vector 'a 'b))) (vector-set! v 1 (f (- n 1))) (+ 1 (vector-ref v 1)))"), 3000L);
    }

    @Test
    public void anOperationWithACallForAnOperandIsNeverQuickened() throws IOException {
        // The call's value comes from a call site, not from an instruction the Bytecode DSL
        // quickens: + reads both operands boxed, and the 1 needs no local.
        resumedCompilations(program("(+ 1 (f (- n 1)))"), 3000L);
    }
}
