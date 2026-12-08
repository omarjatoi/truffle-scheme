package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.junit.Test;

/**
 * M15-54: the expander group's libraries (AGENTS.md "Areas", EXP). SRFI 139's syntax parameters,
 * core forms of the expander (design.md D3, "Syntax parameters"): a keyword's transformer adjusted
 * for the expansion of a body, which every use of its binding sees, those a macro introduces
 * included; and {@code (srfi 211 syntax-parameter)}, their re-export, 211's one library (D21).
 * SRFI 139's own tests (tests/srfi/139) and ours for 211 (tests/srfi-ours/211) run in the SRFI
 * targets.
 */
public class SrfiExpTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 139, Syntax parameters (mnemonic: syntax-parameters). */
    private static final List<String> SRFI_139 = List.of("(srfi 139)", "(srfi 139 syntax-parameters)", "(srfi :139)", "(srfi :139 syntax-parameters)", "(srfi srfi-139)",
                    "(srfi syntax-parameters-139)", "(srfi syntax-parameters)");

    private static final String IMPORTS = "(import (scheme base) (scheme write) (srfi 139))\n";

    /** SRFI 139's first example: a loop that {@code abort} leaves, abort a syntax parameter. */
    private static final String FOREVER = """
                    (define-syntax-parameter abort
                      (syntax-rules ()
                        ((_ . _) (syntax-error "abort used outside of a loop"))))
                    (define-syntax forever
                      (syntax-rules ()
                        ((forever body1 body2 ...)
                         (call-with-current-continuation
                          (lambda (escape)
                            (syntax-parameterize
                                ((abort (syntax-rules ()
                                          ((abort value (... ...)) (escape value (... ...))))))
                              (let loop () body1 body2 ... (loop))))))))
                    """;

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    private static PolyglotException error(String program) {
        try (Context context = Context.newBuilder(SCHEME).out(new ByteArrayOutputStream()).build()) {
            return assertThrows(PolyglotException.class, () -> context.eval(SCHEME, program));
        }
    }

    private static void assertSyntaxError(String program, String message) {
        PolyglotException e = error(program);
        assertTrue(e.getMessage(), e.getMessage().startsWith("syntax error: ") && e.getMessage().contains(message));
    }

    // ------------------------------------------------------------------------------------------
    // The libraries

    /**
     * Every name of SRFI 139, and 211's syntax-parameter library, imported into one program: R7RS
     * §5.2 makes an identifier imported twice with different bindings an error, so it runs only if
     * all give the same two keywords.
     */
    @Test
    public void oneBindingByEveryName() {
        String program = "(import (scheme base) (scheme write) " + String.join(" ", SRFI_139) + " (srfi 211 syntax-parameter))\n" + FOREVER +
                        "(write (let ((i 0)) (forever (set! i (+ i 1)) (when (= i 3) (abort 'done)))))";
        assertEquals("done", run(program));
    }

    @Test
    public void srfi211IsOnlyItsSyntaxParameterLibrary() {
        assertEquals("ok", run("""
                        (import (scheme base) (scheme write) (srfi 211 syntax-parameter))
                        (define-syntax-parameter it (syntax-rules () ((_) 'ok)))
                        (write (it))"""));
        String message = error("(import (srfi 211))").getMessage();
        assertTrue(message, message.contains("SRFI 211 has no such library (only (srfi 211 syntax-parameter) is provided"));
        assertTrue(error("(import (srfi 211 syntax-rules))").getMessage().contains("(srfi 211 syntax-rules)"));
    }

    /**
     * D21's opt-in: the interaction environment, which finds R7RS's core forms by name (D15),
     * doesn't find these, which a REPL gets by importing (srfi 139).
     */
    @Test
    public void theInteractionEnvironmentImportsThem() {
        for (String name : List.of("define-syntax-parameter", "syntax-parameterize")) {
            PolyglotException e = error("(display " + name + ")");
            assertTrue(e.getMessage(), e.getMessage().contains("unbound variable") && e.getMessage().contains(name));
        }
        assertEquals("01", run("(display 0) (import (srfi 139)) (define-syntax-parameter p (syntax-rules () ((_) 1))) (display (p))"));
    }

    // ------------------------------------------------------------------------------------------
    // What syntax-parameterize does

    @Test
    public void theExamplesOfSrfi139() {
        assertEquals("10", run(IMPORTS + FOREVER + """
                        (write (let ((i 0))
                                 (forever (set! i (+ 1 i)) (when (= i 10) (abort)))
                                 i))"""));
        // The second: lambda^, whose return leaves the procedure.
        assertEquals("(0 6 1)", run(IMPORTS + """
                        (define-syntax-parameter return
                          (syntax-rules () ((_ . _) (syntax-error "return used outside of a lambda^"))))
                        (define-syntax lambda^
                          (syntax-rules ()
                            ((lambda^ formals body1 body2 ...)
                             (lambda formals
                               (call-with-current-continuation
                                (lambda (escape)
                                  (syntax-parameterize
                                      ((return (syntax-rules ()
                                                 ((return value (... ...)) (escape value (... ...))))))
                                    body1 body2 ...)))))))
                        (define product
                          (lambda^ (list)
                            (fold-left (lambda (n o) (if (zero? n) (return 0) (* n o))) 1 list)))
                        (define (fold-left f acc l) (if (null? l) acc (fold-left f (f (car l) acc) (cdr l))))
                        (write (list (product '(1 2 3 0 5)) (product '(1 2 3)) (product '())))"""));
    }

    @Test
    public void theDefaultOutsideTheBody() {
        assertEquals("(new old (inner outer) old)", run(IMPORTS + """
                        (define-syntax-parameter foo (syntax-rules () ((_) 'old)))
                        (write (list (syntax-parameterize ((foo (syntax-rules () ((_) 'new)))) (foo))
                                     (foo)
                                     (syntax-parameterize ((foo (syntax-rules () ((_) 'outer))))
                                       (list (syntax-parameterize ((foo (syntax-rules () ((_) 'inner)))) (foo))
                                             (foo)))
                                     (foo)))"""));
    }

    /**
     * The binding is adjusted, not shadowed (SRFI 139): a macro defined outside the body whose
     * template uses the keyword sees the new transformer when it is used inside; an identifier
     * with the name but another binding doesn't.
     */
    @Test
    public void adjustedNotShadowed() {
        assertEquals("(new local)", run(IMPORTS + """
                        (define-syntax-parameter foo (syntax-rules () ((_) 'old)))
                        (define-syntax call-foo (syntax-rules () ((_) (foo))))
                        (write (syntax-parameterize ((foo (syntax-rules () ((_) 'new))))
                                 (list (call-foo)
                                       (let ((foo (lambda () 'local))) (foo)))))"""));
    }

    @Test
    public void aBodysOwnParameterAndItsDefinitions() {
        assertEquals("(2 3 1)", run(IMPORTS + """
                        (define (f)
                          (define-syntax-parameter p (syntax-rules () ((_) 1)))
                          (define (g) (p))
                          (list (syntax-parameterize ((p (syntax-rules () ((_) 2))))
                                  (define x (p))
                                  x)
                                (syntax-parameterize ((p (syntax-rules () ((_) 3))))
                                  ((lambda () (p))))
                                (g)))
                        (write (f))"""));
    }

    /** A library exports a syntax parameter; a program that imports it adjusts it. */
    @Test
    public void aLibrarysParameter() {
        assertEquals("(default 7)", run("""
                        (define-library (lib)
                          (import (scheme base) (srfi 139))
                          (export it show-it)
                          (begin
                            (define-syntax-parameter it (syntax-rules () ((_) 'default)))
                            (define-syntax show-it (syntax-rules () ((_) (it))))))
                        (import (scheme base) (scheme write) (srfi 139) (lib))
                        (write (list (show-it) (syntax-parameterize ((it (syntax-rules () ((_) 7)))) (show-it))))"""));
    }

    @Test
    public void errors() {
        assertSyntaxError(IMPORTS + FOREVER + "(abort)", "abort used outside of a loop");
        assertSyntaxError(IMPORTS + "(define-syntax m (syntax-rules () ((_) 1))) (syntax-parameterize ((m (syntax-rules () ((_) 2)))) (m))",
                        "m is not a syntax parameter");
        assertSyntaxError(IMPORTS + "(define x 1) (syntax-parameterize ((x (syntax-rules () ((_) 2)))) x)", "x is not a syntax parameter");
        assertSyntaxError(IMPORTS + "(define-syntax-parameter p (syntax-rules () ((_) 1))) (syntax-parameterize ((p 5)) (p))", "not a transformer");
        assertSyntaxError(IMPORTS + "(define-syntax-parameter p (syntax-rules () ((_) 1)))\n" +
                        "(syntax-parameterize ((p (syntax-rules () ((_) 2))) (p (syntax-rules () ((_) 3)))) (p))", "syntax-parameterize of p twice");
        assertSyntaxError(IMPORTS + "(define-syntax-parameter p (syntax-rules () ((_) 1))) (syntax-parameterize ((p (syntax-rules () ((_) 2)))))",
                        "syntax-parameterize needs bindings and a body");
        assertSyntaxError(IMPORTS + "(display (define-syntax-parameter p (syntax-rules () ((_) 1))))", "define-syntax-parameter is only allowed at the top level or in a body");
        assertSyntaxError(IMPORTS + "(define-syntax-parameter p)", "define-syntax-parameter takes a keyword and a transformer");
        assertSyntaxError(IMPORTS + "(define-syntax-parameter p (syntax-rules () ((_) 1))) (display p)", "syntax keyword used as an expression");
    }

    /**
     * Source positions through the expansion (design.md D13, "Macros", M14-05): the adjusted
     * transformer's template code is located at the keyword's use, as any macro's is; the default
     * transformer's syntax error is a syntax error.
     */
    @Test
    public void errorsAreLocatedAtTheUse() {
        PolyglotException e = error(IMPORTS + """
                        (define-syntax-parameter p (syntax-rules () ((_ x) x)))
                        (define (f y)
                          (syntax-parameterize ((p (syntax-rules () ((_ x) (car x)))))
                            (list 1
                                  (p y))))
                        (f 5)""");
        assertEquals(e.getMessage(), 6, e.getSourceLocation().getStartLine());
        assertEquals(e.getMessage(), 11, e.getSourceLocation().getStartColumn());
        PolyglotException outside = error(IMPORTS + FOREVER + "(define (f)\n  (abort 1))");
        assertTrue(outside.getMessage(), outside.getMessage().startsWith("syntax error: abort used outside of a loop"));
    }

    /** Rule 4: nesting syntax-parameterize forms recurses in no Java. */
    @Test
    public void deepNestingDoesNotRecurse() {
        int depth = 20_000;
        StringBuilder program = new StringBuilder(IMPORTS).append("(define-syntax-parameter p (syntax-rules () ((_) 0)))\n(write (list ");
        for (int i = 1; i <= depth; i++) {
            program.append("(syntax-parameterize ((p (syntax-rules () ((_) ").append(i).append(")))) ");
        }
        program.append("(p)").append(")".repeat(depth)).append(" (p)))");
        assertEquals("(" + depth + " 0)", run(program.toString()));
    }
}
