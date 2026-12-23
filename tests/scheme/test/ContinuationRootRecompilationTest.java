package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

/**
 * The first resume of a continuation root's frame by a compiled prompt driver (design.md
 * "Continuations"; {@code PromptDriver.ResumeNode}). Past its inline cache, the driver asked the root
 * for its call target in compiled code, and a root that had none yet, one never resumed, left that
 * code and invalidated it. So each procedure a prompt resumed for the first time was another
 * compilation of {@code %call-with-prompt}, until Graal took them for a deoptimization cycle and gave
 * up ("Deopt taken too many times", in SRFI 226's own tests compiled at once).
 */
public class ContinuationRootRecompilationTest {

    private static final String SCHEME = "scheme";

    @Test
    public void aProcedureResumedForTheFirstTimeDoesNotInvalidateTheDriver() throws IOException {
        int procedures = 60;
        StringBuilder program = new StringBuilder();
        for (int i = 0; i < procedures; i++) {
            program.append("(define (f").append(i).append(") (+ ").append(i).append(" (raise-continuable 0)))\n");
        }
        // No clause matches, so the guard's prompt resumes the frames of f, to raise again in them.
        program.append("(define (run f) (with-exception-handler (lambda (e) e) (lambda () (guard (e (#f 'none)) (f)))))\n");
        program.append("(+");
        for (int i = 0; i < procedures; i++) {
            program.append(" (run f").append(i).append(")");
        }
        program.append(")");
        Path log = Files.createTempFile("continuation-root-recompilation", ".log");
        try {
            Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("log.file", log.toString());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
            builder.option("engine.OSR", "false").option("engine.ReturnTypeSpeculation", "false").option("engine.ArgumentTypeSpeculation", "false");
            builder.option("compiler.DeoptCycleDetectionAllowedRepeats", "1").option("engine.TraceCompilation", "true");
            Context context;
            try {
                context = builder.build();
            } catch (IllegalArgumentException e) {
                Assume.assumeNoException("no optimizing Truffle runtime", e);
                throw e;
            }
            try (context) {
                assertEquals(procedures * (procedures - 1) / 2, context.eval(SCHEME, program.toString()).asInt());
            }
            String text = Files.readString(log);
            assertFalse(text, text.contains("opt fail"));
        } finally {
            Files.delete(log);
        }
    }
}
