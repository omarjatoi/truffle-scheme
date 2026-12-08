package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.regex.Pattern;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

/**
 * M15-03's follow-up: compiled code that reads a Latin-1 string's characters in a loop of
 * {@code string-ref} settles, instead of deoptimizing on every call until Graal gives up ("Deopt
 * taken too many times", at {@code SString.codePointAt}). Graal's speculative guard movement moved
 * the null check of a string's {@code wide} array, which only a string that isn't Latin-1 reads, out
 * of the loop and above the test of the storage, where it failed for Latin-1 strings; and the
 * trapping null check it became, of a compressed reference, dropped the speculation that would have
 * kept the next compilation from moving it again (docs/upstream.md, "A trapping null check of a
 * compressed reference drops its speculation"). So every call recompiled the procedure.
 *
 * <p>The compiler runs synchronously, at once, as in the compile modes, and throws when a
 * compilation fails. An invalidated compilation shows in the engine's log as an {@code opt deopt}
 * with {@code Invalidated true}.
 */
public class StringLoopRecompilationTest {

    private static final String SCHEME = "scheme";

    private static final Pattern LEADING_BLANKS_INVALIDATED = Pattern.compile("opt deopt\\s+engine=\\d+\\s+id=\\d+\\s+leading-blanks\\s+\\|Invalidated\\s+true\\|");

    private static int count(Pattern pattern, String text) {
        return (int) pattern.matcher(text).results().count();
    }

    @Test
    public void aLoopOfStringRefOverLatin1StringsIsNotRecompiledOnEveryCall() throws IOException {
        Path log = Files.createTempFile("string-loop-recompilation", ".log");
        try {
            Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("log.file", log.toString()).out(new ByteArrayOutputStream());
            builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
            builder.option("engine.CompilationFailureAction", "Throw").option("engine.TraceCompilation", "true");
            // As in the compile modes (bazel/junit.bzl): neither is part of this bug.
            builder.option("engine.OSR", "false").option("engine.ReturnTypeSpeculation", "false");
            Context context;
            try {
                context = builder.build();
            } catch (IllegalArgumentException e) {
                Assume.assumeNoException("no optimizing Truffle runtime", e);
                throw e;
            }
            try (context) {
                context.eval(SCHEME, "(define (leading-blanks line)" +
                                "  (let skip ((i 0))" +
                                "    (if (and (< i (string-length line)) (char=? (string-ref line i) #\\space)) (skip (+ i 1)) i)))" +
                                "(define (count lines k) (if (null? lines) k (count (cdr lines) (+ k (leading-blanks (car lines))))))");
                // An empty line, then one whose loop runs, then empty lines: the order in which
                // the procedure's paths were first taken, and compiled, that moved the null check.
                assertEquals(2L, context.eval(SCHEME, "(count (cons \"\" (cons \"  x\" (make-list 30 \"\"))) 0)").asLong());
                String warm = Files.readString(log);
                assertTrue(warm, Pattern.compile("opt done\\s+engine=\\d+\\s+id=\\d+\\s+leading-blanks\\s").matcher(warm).find());
                assertFalse(warm, warm.contains("opt failed"));
                assertEquals(0L, context.eval(SCHEME, "(count (make-list 30 \"\") 0)").asLong());
                String all = Files.readString(log);
                assertEquals(all, count(LEADING_BLANKS_INVALIDATED, warm), count(LEADING_BLANKS_INVALIDATED, all));
            }
        } finally {
            Files.delete(log);
        }
    }
}
