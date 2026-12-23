package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.Engine;
import org.graalvm.polyglot.Value;
import org.junit.Test;

import scheme.runtime.SchemeContext;
import scheme.runtime.SchemeLanguage;
import scheme.runtime.value.SSymbol;
import scheme.runtime.value.SymbolTable;

/**
 * What a closed context, or a program, no longer needs is garbage (plan.md M8-02): nothing the
 * language registers with the engine or keeps in a table holds on to it.
 */
public class RetentionTest {

    private static final String SCHEME = "scheme";

    /**
     * Contexts of an embedder's shared engine (docs/embedding.md): once one is closed, its language
     * instance and context are garbage, though the engine lives on. Each context used to add a
     * listener to the engine's allocation reporter (for {@code --memtracer}) that was never
     * removed, which kept every closed context's language instance, its source cache and its code.
     */
    @Test
    public void closedContextsOfASharedEngineAreCollected() {
        try (Engine engine = Engine.newBuilder().option("engine.WarnInterpreterOnly", "false").build()) {
            List<WeakReference<Object>> refs = new ArrayList<>();
            for (int i = 0; i < 3; i++) {
                try (Context context = Context.newBuilder(SCHEME).engine(engine).build()) {
                    context.eval(SCHEME, "(import (scheme base)) (define (f x) (* x x)) (f 12)");
                    context.enter();
                    try {
                        refs.add(new WeakReference<>(SchemeLanguage.get(null)));
                        refs.add(new WeakReference<>(SchemeContext.get(null)));
                    } finally {
                        context.leave();
                    }
                }
            }
            for (WeakReference<Object> ref : refs) {
                assertCollected(ref);
            }
        }
    }

    /**
     * A symbol nothing refers to is garbage, as in most Schemes: a program that makes symbols from
     * strings as it goes ({@code string->symbol}, {@code read}) keeps only the ones it holds. A
     * symbol it still holds is the one interning its name gives back, so {@code eq?} is unchanged.
     */
    @Test
    public void unreferencedSymbolsAreCollected() {
        try (Context context = Context.create(SCHEME)) {
            context.initialize(SCHEME);
            context.enter();
            try {
                SymbolTable symbols = SchemeContext.get(null).symbols;
                SSymbol kept = symbols.intern("m8-02-kept");
                WeakReference<SSymbol> dropped = new WeakReference<>(symbols.intern("m8-02-dropped"));
                assertCollected(dropped);
                assertSame(kept, symbols.intern("m8-02-kept"));
                assertEquals("m8-02-dropped", symbols.intern("m8-02-dropped").toString());
            } finally {
                context.leave();
            }
            // A program that makes a million symbols and keeps the last: the table doesn't keep the rest.
            Value names = context.eval(SCHEME, """
                            (import (scheme base))
                            (let loop ((i 0) (last #f))
                              (if (= i 1000000)
                                  (eq? last (string->symbol (string-append "s" (number->string (- i 1)))))
                                  (loop (+ i 1) (string->symbol (string-append "s" (number->string i))))))
                            """);
            assertTrue(names.asBoolean());
            context.enter();
            try {
                SymbolTable symbols = SchemeContext.get(null).symbols;
                for (int i = 0; i < 50 && symbols.size() > 100_000; i++) {
                    collectGarbage();
                }
                assertTrue("symbols kept: " + symbols.size(), symbols.size() <= 100_000);
            } finally {
                context.leave();
            }
        }
    }

    /**
     * M15-05: a call of a procedure with no parameters leaves nothing of it with the runtime once
     * it has returned. An interpreted call hands its argument array over to the callee's compiled
     * prologue ({@code SchemeContext.callArguments}, design.md "Tail calls keep nothing alive"),
     * which takes it back as it clears the arguments; a procedure with no parameters has none to
     * clear, so its prologue never took the array back, and the procedure stayed in the context
     * until the next interpreted call. SRFI 45's leak test 7 compiled at once ran out of a 128 MB
     * heap so: the thunk of the promise it had forced kept the stream's head. Interpreted, as here,
     * the callee's prologue doesn't take an array back either.
     */
    @Test
    public void aProcedureWithNoParametersIsntKeptOnceItHasReturned() {
        try (Context context = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("engine.Compilation", "false").option("engine.WarnInterpreterOnly", "false").build()) {
            context.eval(SCHEME, """
                            (import (scheme base))
                            (define (make) (let ((s (string->symbol "m15-05-thunk"))) (lambda () s)))
                            (define (run) ((make)) #f)
                            (run)
                            """);
            context.enter();
            try {
                assertCollected(new WeakReference<>(SchemeContext.get(null).symbols.intern("m15-05-thunk")));
            } finally {
                context.leave();
            }
        }
    }

    /**
     * M17-15: a global's old value is garbage once the global is assigned, though the code that read
     * it never runs again, as a top-level form never does (design.md D7): the value a read caches
     * while nothing assigns the global is held weakly. Read by a top-level form, by a procedure
     * called once and by one compiled by then; the procedure the test holds keeps their code.
     */
    @Test
    public void aGlobalsOldValueIsCollectedThoughItsReadersNeverRunAgain() {
        try (Context context = Context.create(SCHEME)) {
            Value drop = context.eval(SCHEME, """
                            (import (scheme base))
                            (define top (string->symbol "m17-15-top"))
                            (define once (string->symbol "m17-15-once"))
                            (define hot (string->symbol "m17-15-hot"))
                            (define (read-once) (symbol? once))
                            (define (read-hot) (symbol? hot))
                            (define read-all
                              (and (symbol? top)
                                   (read-once)
                                   (let loop ((i 0)) (or (= i 100000) (and (read-hot) (loop (+ i 1)))))))
                            (define (drop!) (set! top #f) (set! once #f) (set! hot #f) read-all)
                            drop!
                            """);
            List<WeakReference<SSymbol>> values = symbols(context, "m17-15-top", "m17-15-once", "m17-15-hot");
            collectGarbage();
            for (WeakReference<SSymbol> value : values) {
                assertNotNull("collected though a global holds it", value.get());
            }
            assertTrue(drop.execute().asBoolean());
            for (WeakReference<SSymbol> value : values) {
                assertCollected(value);
            }
            assertTrue(drop.execute().asBoolean());
        }
    }

    /**
     * M17-15: a finished program's top level (its globals, imports and macros) is garbage with its
     * code, though the context lives on (design.md D15), and a procedure it returned keeps what it
     * uses: the context used to keep every program's namespace and bindings. What a macro defined
     * there goes too. The programs pass no procedure to a library's: the call in the library that runs
     * it would keep its code, up to its inline cache's limit (design.md D15).
     */
    @Test
    public void aFinishedProgramsGlobalsAreCollected() {
        try (Context context = Context.create(SCHEME)) {
            Value counter = context.eval(SCHEME, program("m17-15-returned", """
                            (define-syntax add! (syntax-rules () ((_ v n) (begin (set! v (+ v n)) v))))
                            (define count 40)
                            (lambda () (add! count 1) (if (eq? (point-x p) x) count #f))
                            """));
            context.eval(SCHEME, program("m17-15-finished", "(eq? (point-x p) x)"));
            WeakReference<SSymbol> returned = symbols(context, "m17-15-returned").get(0);
            WeakReference<SSymbol> finished = symbols(context, "m17-15-finished").get(0);
            // The engine's source cache drops a program whose Source is garbage when it looks up another.
            collectGarbage();
            context.eval(SCHEME, "(import (scheme base)) (define y 1) y");
            assertCollected(finished);
            assertNotNull("collected though the program's procedure uses it", returned.get());
            assertEquals(41, counter.execute().asInt());
            assertEquals(42, counter.execute().asInt());
            // Its code and macros still expand and run beside later programs.
            assertEquals(43, counter.execute().asInt());
        }
    }

    /** A program whose globals {@code x}, {@code y} and {@code p}, and one a macro introduced, hold the symbol {@code name}, then {@code forms}. */
    private static String program(String name, String forms) {
        return """
                        (import (scheme base))
                        (define-record-type point (make-point x y) point? (x point-x) (y point-y))
                        (define-syntax define-both
                          (syntax-rules () ((_ a b v) (begin (define hidden v) (define a hidden) (define b hidden)))))
                        (define-both x y (string->symbol "%s"))
                        (define p (make-point x y))
                        %s
                        """.formatted(name, forms);
    }

    /** Weak references to the context's symbols of these names. */
    private static List<WeakReference<SSymbol>> symbols(Context context, String... names) {
        context.enter();
        try {
            SymbolTable symbols = SchemeContext.get(null).symbols;
            List<WeakReference<SSymbol>> refs = new ArrayList<>();
            for (String name : names) {
                refs.add(new WeakReference<>(symbols.intern(name)));
            }
            return refs;
        } finally {
            context.leave();
        }
    }

    /** Collects garbage until {@code ref} is cleared, or fails. */
    static void assertCollected(WeakReference<?> ref) {
        for (int i = 0; i < 50 && ref.get() != null; i++) {
            collectGarbage();
        }
        assertNull("still reachable after 50 collections: " + ref.get(), ref.get());
    }

    /** A collection, and time for the cleared references to be enqueued. */
    private static void collectGarbage() {
        System.gc();
        // Some garbage, so that a collector that skips an explicit request still runs.
        byte[][] garbage = new byte[64][];
        for (int k = 0; k < garbage.length; k++) {
            garbage[k] = new byte[1 << 16];
        }
        try {
            Thread.sleep(10);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
