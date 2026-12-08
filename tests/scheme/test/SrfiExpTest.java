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
 * M15-54, M15-55, M15-56 and M15-57: the expander group's libraries (AGENTS.md "Areas", EXP). SRFI 139's syntax parameters,
 * core forms of the expander (design.md D3, "Syntax parameters"): a keyword's transformer adjusted
 * for the expansion of a body, which every use of its binding sees, those a macro introduces
 * included; and {@code (srfi 211 syntax-parameter)}, their re-export, 211's one library (D21).
 * SRFI 188's splicing let-syntax and letrec-syntax, 212's alias and 206's auxiliary syntax
 * (D3). SRFI 147's define-syntax, let-syntax and letrec-syntax, whose transformer spec may be a
 * keyword or a macro use, and 149's syntax-rules, (scheme base)'s (D3). SRFI 251's bodies, D14's,
 * a group that defines again what an earlier group defined nesting its scope (D14, "Groups of
 * definitions"). SRFI 139's, 188's and 147's own tests (tests/srfi) and ours for 211, 212, 206,
 * 149 and 251 (tests/srfi-ours) run in the SRFI targets.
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

    // ------------------------------------------------------------------------------------------
    // M15-55: SRFI 188's splicing forms, 212's alias, 206's auxiliary syntax (design.md D3)

    /** Every name of SRFI 188, 212 and 206 (D21), each imported twice: one binding each. */
    @Test
    public void srfi188And212And206ByEveryName() {
        assertEquals("(1 2 #t)", run("""
                        (import (scheme base) (scheme write)
                                (srfi 188) (srfi :188) (srfi srfi-188)
                                (srfi 212) (srfi 212 aliases) (srfi :212) (srfi :212 aliases) (srfi srfi-212) (srfi aliases-212) (srfi aliases)
                                (srfi 206) (srfi 206 auxiliary-syntax-keywords) (srfi :206) (srfi :206 auxiliary-syntax-keywords) (srfi srfi-206)
                                (srfi auxiliary-syntax-keywords-206) (srfi auxiliary-syntax-keywords))
                        (splicing-let-syntax ((one (syntax-rules () ((_) 1))))
                          (define x (one)))
                        (alias y x)
                        (set! y 2)
                        (define-auxiliary-syntax otherwise else)
                        (write (list 1 x (cond (otherwise #t))))"""));
    }

    @Test
    public void theInteractionEnvironmentImportsTheM1555Forms() {
        for (String name : List.of("splicing-let-syntax", "splicing-letrec-syntax", "alias", "define-auxiliary-syntax", "auxiliary-syntax-name")) {
            PolyglotException e = error("(display " + name + ")");
            assertTrue(e.getMessage(), e.getMessage().contains("unbound variable") && e.getMessage().contains(name));
        }
        // In the interaction environment (no leading import), after an import.
        assertEquals("(2 2 1)", run("""
                        (define x 1)
                        (import (srfi 188) (srfi 212))
                        (alias y x)
                        (set! y 2)
                        (splicing-let-syntax ((one (syntax-rules () ((_) 1))))
                          (define z (one)))
                        (write (list x y z))"""));
    }

    /**
     * SRFI 188 at the top level: definitions among the forms are the unit's own, and a macro
     * defined there, which a library exports, keeps using the splicing form's keyword from the
     * importing program (the keywords are persistent bindings at the top level).
     */
    @Test
    public void splicingAtTheTopLevelOfALibrary() {
        assertEquals("((a a) (1 1 1 1) 5)", run("""
                        (define-library (lib)
                          (import (scheme base) (srfi 188))
                          (export twice four-times five)
                          (begin
                            (splicing-letrec-syntax ((two (syntax-rules () ((_ e) (list e e)))))
                              (define (twice x) (two x))
                              (define-syntax four-times
                                (syntax-rules () ((_ e) (append (two e) (two e)))))
                              (define five 5))))
                        (import (scheme base) (scheme write) (lib))
                        (write (list (twice 'a) (four-times 1) five))"""));
        // The keyword is not visible outside: m is the program's variable, which nothing defines.
        PolyglotException outside = error("(import (scheme base) (srfi 188)) (splicing-let-syntax ((m (syntax-rules () ((_) 1)))) (define x (m))) (m)");
        assertTrue(outside.getMessage(), outside.getMessage().contains("unbound variable") && outside.getMessage().contains("m"));
    }

    /** SRFI 188's examples: a body's definitions are spliced, let-syntax's aren't; an expression is let-syntax. */
    @Test
    public void splicingInABodyAndInAnExpression() {
        assertEquals("(let-syntax splicing-let-syntax 3 outer 7)", run("""
                        (import (scheme base) (scheme write) (srfi 188))
                        (write (list (let ((x 'let-syntax))
                                       (let-syntax () (define x 'splicing-let-syntax) #f)
                                       x)
                                     (let ((x 'let-syntax))
                                       (splicing-let-syntax () (define x 'splicing-let-syntax) #f)
                                       x)
                                     (let ((x #t))
                                       (splicing-letrec-syntax ((f (syntax-rules () ((f) x))))
                                         (define x 3)
                                         (f)))
                                     (let ((x 'outer))
                                       (splicing-let-syntax ((m (syntax-rules () ((m) x))))
                                         (let ((x 'inner)) (m))))
                                     (car (list (splicing-letrec-syntax ((m (syntax-rules () ((_) 7)))) (m))))))"""));
    }

    @Test
    public void splicingErrors() {
        String imports = "(import (scheme base) (scheme write) (srfi 188))\n";
        assertSyntaxError(imports + "(display (splicing-let-syntax ((m (syntax-rules () ((_) 1))))))", "splicing-let-syntax needs bindings and a body");
        assertSyntaxError(imports + "(splicing-letrec-syntax)", "splicing-letrec-syntax needs bindings");
        assertSyntaxError(imports + "(splicing-let-syntax ((m (syntax-rules ())) (m (syntax-rules ()))) 1)", "duplicate keyword m");
        assertSyntaxError(imports + "(splicing-let-syntax ((m 5)) 1)", "not a transformer");
        assertSyntaxError(imports + "(define (f) (splicing-let-syntax () (define x 1)) (define x 2) x)", "duplicate definition of x");
    }

    @Test
    public void aliases() {
        String imports = "(import (scheme base) (scheme write) (srfi 212) (srfi 139))\n";
        // A variable of an outer procedure, captured; a global; syntax; a syntax parameter.
        assertEquals("(3 (2 1) yes 7)", run(imports + """
                        (define g '())
                        (define (counter)
                          (define n 0)
                          (lambda () (alias m n) (set! m (+ m 1)) n))
                        (define (push! v) (alias l g) (set! l (cons v l)))
                        (define-syntax-parameter p (syntax-rules () ((_) 0)))
                        (alias q p)
                        (alias whenever if)
                        (write (let ((c (counter)))
                                 (c) (c)
                                 (push! 1) (push! 2)
                                 (list (c) g (whenever #t 'yes 'no) (syntax-parameterize ((q (syntax-rules () ((_) 7)))) (p)))))"""));
        assertSyntaxError(imports + "(alias x)", "alias takes two identifiers");
        assertSyntaxError(imports + "(alias x (car y))", "alias takes two identifiers");
        assertSyntaxError(imports + "(display (alias x car))", "alias is only allowed at the top level or in a body");
        assertSyntaxError(imports + "(define (f) (define x 1) (alias x car) x)", "duplicate definition of x");
        assertSyntaxError(imports + "(define (f y) (alias x y) (define y 2) x)", "alias of y, which a later definition binds");
        assertSyntaxError(imports + "(alias first car) (define car 1)", "alias of car, which a later definition binds");
        assertSyntaxError(imports + "(alias cons* cons) (set! cons* 1)", "set! of an imported variable");
    }

    /** SRFI 206: one binding per name, R7RS's auxiliary syntax among them, and syntax parameters. */
    @Test
    public void auxiliarySyntax() {
        String imports = "(import (scheme base) (scheme write) (srfi 206) (srfi 139))\n";
        assertEquals("(other 2 #t inside)", run(imports + """
                        (define-auxiliary-syntax otherwise else)
                        (define-auxiliary-syntax key)
                        (define-syntax key? (syntax-rules (key) ((_ key) #t) ((_ _) #f)))
                        (write (list (cond (#f 'no) (otherwise 'other))
                                     (case 1 ((1) => (lambda (x) (+ x 1))))
                                     (let () (define-auxiliary-syntax k key) (key? k))
                                     (syntax-parameterize ((key (syntax-rules () ((_) 'inside)))) (key))))"""));
        // R7RS's auxiliary syntax is a syntax parameter whose default is the syntax error.
        assertEquals("(else-adjusted #t)", run(imports + """
                        (write (syntax-parameterize ((else (syntax-rules () ((_) 'else-adjusted))))
                                 (list (else) (cond (else #t)))))"""));
        assertSyntaxError(imports + "(define-auxiliary-syntax key) (key 1)", "key is auxiliary syntax, which only a macro's pattern can use");
        assertSyntaxError(imports + "(define-auxiliary-syntax key) (display key)", "syntax keyword used as an expression");
        assertSyntaxError(imports + "(define-auxiliary-syntax)", "define-auxiliary-syntax takes a keyword and, optionally, a name");
        assertSyntaxError(imports + "(define-auxiliary-syntax k \"name\")", "define-auxiliary-syntax takes a keyword and, optionally, a name");
        assertSyntaxError(imports + "(display (define-auxiliary-syntax k))", "define-auxiliary-syntax is only allowed at the top level or in a body");
        assertSyntaxError(imports + "(else)", "else is auxiliary syntax");
    }

    /** (srfi 206 all) only through only; the same keyword from two libraries is one binding (R7RS §5.2). */
    @Test
    public void theMagicLibrary() {
        assertEquals("(#t #t)", run("""
                        (define-library (a) (import (scheme base) (srfi 206)) (export in) (begin (define-auxiliary-syntax in)))
                        (define-library (b) (import (only (srfi 206 all) in)) (export in))
                        (import (scheme base) (scheme write) (a) (b) (prefix (only (srfi 206 all) in else) aux:) (only (srfi 206 all) =>))
                        (define-syntax in? (syntax-rules (in) ((_ in) #t) ((_ _) #f)))
                        (write (list (in? aux:in) (cond (aux:else #t))))"""));
        for (String set : List.of("(srfi 206 all)", "(prefix (srfi 206 all) p:)", "(except (srfi 206 all) x)", "(rename (srfi 206 all) (x y))")) {
            assertSyntaxError("(import " + set + ")", "(srfi 206 all) can only be imported as (only (srfi 206 all) identifier ...)");
        }
        assertSyntaxError("(import (scheme base) (only (srfi 206 all) car))", "imports car twice, with different bindings");
    }

    /**
     * Source positions (D13, "Macros", M14-05): code spliced from a splicing form, and the
     * expansion of its keyword, are located where they are written; an alias's variable at its
     * reference.
     */
    @Test
    public void m1555ErrorsAreLocatedWhereWritten() {
        PolyglotException e = error("""
                        (import (scheme base) (srfi 188) (srfi 212))
                        (splicing-let-syntax ((first (syntax-rules () ((_ x) (car x)))))
                          (define (f y)
                            (list 1
                                  (first y))))
                        (f 5)""");
        assertEquals(e.getMessage(), 5, e.getSourceLocation().getStartLine());
        assertEquals(e.getMessage(), 11, e.getSourceLocation().getStartColumn());
        PolyglotException alias = error("""
                        (import (scheme base) (srfi 212))
                        (define (g y)
                          (alias z y)
                          (list 1
                                (car z)))
                        (g 5)""");
        assertEquals(alias.getMessage(), 5, alias.getSourceLocation().getStartLine());
        assertEquals(alias.getMessage(), 9, alias.getSourceLocation().getStartColumn());
    }

    /** Rule 4: nested splicing forms recurse in no Java, at the top level, in a body and in an expression. */
    @Test
    public void deepSplicingDoesNotRecurse() {
        int depth = 20_000;
        String open = "(splicing-let-syntax ((m (syntax-rules () ((_) 1)))) ".repeat(depth);
        String close = ")".repeat(depth);
        String imports = "(import (scheme base) (scheme write) (srfi 188))\n";
        assertEquals("1", run(imports + open + "(define x (m))" + close + " (write x)"));
        assertEquals("1", run(imports + "(write (let () " + open + "(define x (m))" + close + " x))"));
        assertEquals("1", run(imports + "(write " + open + "(m)" + close + ")"));
    }

    // ------------------------------------------------------------------------------------------
    // M15-56: SRFI 147's custom transformers, 149's templates (design.md D3)

    /** A program's imports for SRFI 147: its four names in place of (scheme base)'s. */
    private static final String IMPORTS_147 = "(import (except (scheme base) define-syntax let-syntax letrec-syntax syntax-rules) (scheme write) (srfi 147))\n";

    /** A custom transformer: its uses expand into a syntax-rules. */
    private static final String SIMPLE = """
                    (define-syntax simple
                      (syntax-rules ()
                        ((_ . rules) (syntax-rules () . rules))))
                    """;

    /**
     * Every name of SRFI 147 and 149 (D21), each imported thrice: one binding each. 147's and
     * 149's syntax-rules are (scheme base)'s, so importing them with it is no error.
     */
    @Test
    public void srfi147And149ByEveryName() {
        assertEquals("(42 (1 2 3))", run("""
                        (import (except (scheme base) define-syntax let-syntax letrec-syntax)
                                (scheme write)
                                (srfi 147) (srfi :147) (srfi srfi-147)
                                (srfi 149) (srfi :149) (srfi srfi-149))
                        (define-syntax answer (syntax-rules () ((_) 42)))
                        (define-syntax fn lambda)
                        (write (list ((fn () (answer))) (let-syntax ((m (syntax-rules () ((_ (a ...) ...) '(a ... ...))))) (m (1) (2 3)))))"""));
    }

    /**
     * Opt-in (D21, D3): (scheme base)'s define-syntax keeps R7RS's transformer spec, so a core
     * form's keyword there is still the syntax error; the interaction environment gets 147's by
     * importing it.
     */
    @Test
    public void onlyAnImportGivesThem() {
        assertSyntaxError("(import (scheme base))\n(define-syntax fn lambda)", "not a transformer");
        assertSyntaxError("(import (scheme base))\n" + SIMPLE + "(define-syntax m (simple ((_) 1)))", "not a transformer");
        // The interaction environment (no leading import): R7RS's, then 147's after an import.
        assertSyntaxError("(define-syntax fn lambda)", "not a transformer");
        assertEquals("3", run("(display 0) (import (srfi 147)) (define-syntax fn lambda) (display ((fn (x) (+ x 1)) 2))").substring(1));
        PolyglotException e = error("(display %srfi-147-define-syntax)");
        assertTrue(e.getMessage(), e.getMessage().contains("syntax keyword used as an expression"));
    }

    /** SRFI 147's examples: custom transformers in define-syntax, let-syntax and letrec-syntax. */
    @Test
    public void customTransformers() {
        assertEquals("42 (bar 42) 43 foo", run(IMPORTS_147 + SIMPLE + """
                        (define-syntax bar-rules
                          (simple ((_ (pattern template) ...) (simple (pattern '(bar template)) ...))))
                        (define-syntax foo (simple ((_) 42)))
                        (define-syntax bar (bar-rules ((_ x) x)))
                        (write (foo)) (display " ")
                        (write (bar 42)) (display " ")
                        (write (letrec-syntax ((foo (simple ((_) 43)))) (foo))) (display " ")
                        (write (let-syntax ((simple (simple ((_) 'foo)))) (simple)))"""));
    }

    /**
     * A keyword as a transformer spec: an alias of its binding, whatever its kind, so a
     * syntax-rules literal matches either (SRFI 147: "essentially becomes an alias").
     */
    @Test
    public void keywordsAreAliases() {
        assertEquals("(42 #t #t yes)", run(IMPORTS_147 + """
                        (define-syntax fn lambda)
                        (define-syntax is-lambda? (syntax-rules (lambda) ((_ lambda) #t) ((_ x) #f)))
                        (define-syntax otherwise else)
                        (write (list ((fn (x) (* 2 x)) 21)
                                     (is-lambda? fn)
                                     (let () (define-syntax f2 fn) (is-lambda? f2))
                                     (cond (#f 'no) (otherwise 'yes))))"""));
    }

    /**
     * (begin definition ... spec): the definitions go where the binding construct puts them (D3),
     * variables included, at the top level, in a body, in let-syntax's and letrec-syntax's own
     * bodies; and a begin may end in another macro use, or another begin.
     */
    @Test
    public void definitionsBeforeTheSpec() {
        String counter = """
                        (define-syntax counter
                          (syntax-rules ()
                            ((_)
                             (begin
                               (define count 0)
                               (define (bump!) (set! count (+ count 1)) count)
                               (syntax-rules () ((_) (bump!)))))))
                        """;
        assertEquals("(3 (1 2) (1 2) (1 2) 2)", run(IMPORTS_147 + SIMPLE + counter + """
                        (define-syntax tick (counter))
                        (tick) (tick)
                        (write (list (tick)
                                     (let () (define-syntax tock (counter)) (list (tock) (tock)))
                                     (let-syntax ((tock (counter))) (list (tock) (tock)))
                                     (letrec-syntax ((tock (counter))) (list (tock) (tock)))
                                     (let ()
                                       (define-syntax two (begin (define a 1) (begin (define b 1) (simple ((_) (+ a b))))))
                                       (two))))"""));
    }

    /**
     * letrec-syntax's keywords are bound before its specs (to the placeholder R7RS's letrec-syntax
     * binds), so a spec that uses a later keyword is that error, not the keyword's outer binding;
     * a template may use any of them.
     */
    @Test
    public void letrecSyntaxScopes() {
        assertSyntaxError(IMPORTS_147 + SIMPLE + "(define-syntax later (simple ((_) 'outer)))\n(letrec-syntax ((early later) (later (simple ((_) 'inner)))) (early))",
                        "used before its transformer is defined");
        assertSyntaxError(IMPORTS_147 + SIMPLE + "(letrec-syntax ((early (later)) (later (simple ((_) 'inner)))) (early))", "used before its transformer is defined");
        assertEquals("inner", run(IMPORTS_147 + SIMPLE + "(letrec-syntax ((early (simple ((_) (later)))) (later (simple ((_) 'inner)))) (display (early)))"));
        assertEquals("outer", run(IMPORTS_147 + SIMPLE + "(define-syntax later (simple ((_) 'outer)))\n(let-syntax ((early later) (later (simple ((_) 'inner)))) (display (early)))"));
    }

    /** What isn't a transformer spec is a syntax error, named as SRFI 147's forms; syntax-error is its own. */
    @Test
    public void transformerErrors() {
        assertSyntaxError(IMPORTS_147 + "(define-syntax m 5)", "not a transformer");
        assertSyntaxError(IMPORTS_147 + "(define-syntax m car)", "not a transformer");
        assertSyntaxError(IMPORTS_147 + "(define-syntax m (begin))", "begin needs a transformer spec");
        assertSyntaxError(IMPORTS_147 + "(define-syntax m (lambda (x) x))", "not a transformer");
        assertSyntaxError(IMPORTS_147 + "(define-syntax bad (syntax-rules () ((_) (syntax-error \"no rules\"))))\n(define-syntax m (bad))", "no rules");
        assertSyntaxError(IMPORTS_147 + "(define-syntax m)", "define-syntax takes a keyword and a transformer");
        assertSyntaxError(IMPORTS_147 + "(let-syntax ((m (syntax-rules ()))))", "let-syntax needs bindings and a body");
        assertSyntaxError(IMPORTS_147 + "(letrec-syntax ((m (syntax-rules ())) (m (syntax-rules ()))) 1)", "duplicate keyword m");
        assertSyntaxError(IMPORTS_147 + "(write (define-syntax m (syntax-rules ())))", "define-syntax is only allowed at the top level or in a body");
        assertSyntaxError(IMPORTS_147 + "(import (scheme eval))\n(eval '(define-syntax m (syntax-rules ())) (environment '(srfi 147)))", "immutable");
    }

    /**
     * Source positions (D13, "Macros", M14-05): the template of a transformer that a custom
     * transformer made is located at its keyword's use; a spec that isn't one at the spec.
     */
    @Test
    public void m1556ErrorsAreLocatedWhereWritten() {
        PolyglotException e = error(IMPORTS_147 + SIMPLE + """
                        (define-syntax first (simple ((_ x) (car x))))
                        (define (f y)
                          (list 1
                                (first y)))
                        (f 5)""");
        assertEquals(e.getMessage(), 8, e.getSourceLocation().getStartLine());
        assertEquals(e.getMessage(), 9, e.getSourceLocation().getStartColumn());
        PolyglotException spec = error(IMPORTS_147 + "(define (g)\n  (define-syntax m\n    (car 1))\n  (m))");
        assertEquals(spec.getMessage(), 4, spec.getSourceLocation().getStartLine());
        assertEquals(spec.getMessage(), 5, spec.getSourceLocation().getStartColumn());
    }

    /**
     * Use-site scopes (D3): a body's macro that expands to a definition of its argument defines it
     * for the body, whether the body or its enclosing scope binds the macro, and its own
     * introduced definitions stay hidden.
     */
    @Test
    public void useSiteScopes() {
        assertEquals("(1 2 3)", run("""
                        (import (scheme base) (scheme write))
                        (define-syntax def-outer (syntax-rules () ((_ id v) (define id v))))
                        (define x 'top)
                        (write (let ()
                                 (define-syntax def-inner (syntax-rules () ((_ id v) (begin (define x 'hidden) (define id v)))))
                                 (def-outer a 1)
                                 (def-inner b 2)
                                 (def-inner c (if (eq? x 'top) 3 'captured))
                                 (list a b c)))"""));
    }

    /**
     * Rule 4: a transformer spec reduced through a chain of macro uses and of begins, and nested
     * let-syntax and letrec-syntax forms, recurse in no Java.
     */
    @Test
    public void deepCustomTransformersDoNotRecurse() {
        int depth = 20_000;
        String peel = "(define-syntax peel (syntax-rules () ((_ spec) spec)))\n";
        String spec = "(peel ".repeat(depth) + "(syntax-rules () ((_) 1))" + ")".repeat(depth);
        assertEquals("1", run(IMPORTS_147 + peel + "(define-syntax m " + spec + ")\n(write (m))"));
        assertEquals("1", run(IMPORTS_147 + peel + "(write (let () (define-syntax m " + spec + ") (m)))"));
        StringBuilder begins = new StringBuilder();
        for (int i = 0; i < depth; i++) {
            begins.append("(begin (define-syntax k").append(i).append(" (syntax-rules () ((_) ").append(i).append("))) ");
        }
        begins.append("(syntax-rules () ((_) (k1))))").append(")".repeat(depth - 1));
        assertEquals("1", run(IMPORTS_147 + "(define-syntax m " + begins + ")\n(write (m))"));
        assertEquals("1", run(IMPORTS_147 + "(write (let-syntax ((m " + begins + ")) (m)))"));
        // Nested binding forms: each level adds a scope to everything inside it, so the sets share
        // their structure (design.md D3, "Scope sets"; //tests:space_let_syntax_deep bounds the heap).
        String lets = "(let-syntax ((m (syntax-rules () ((_) 1)))) ".repeat(depth) + "(m)" + ")".repeat(depth);
        assertEquals("1", run(IMPORTS_147 + "(write " + lets + ")"));
        String letrecs = "(letrec-syntax ((m (syntax-rules () ((_) 1)))) ".repeat(depth) + "(m)" + ")".repeat(depth);
        assertEquals("1", run(IMPORTS_147 + "(write " + letrecs + ")"));
    }

    /** SRFI 149's examples through (srfi 149), and its syntax-rules is (scheme base)'s. */
    @Test
    public void srfi149Templates() {
        assertEquals("(1 2 3 4 5 6)(((bar 1) (bar 2)) ((baz 3) (baz 4)))(((1 a) (1 b)) ((2 c)))", run("""
                        (import (scheme base) (scheme write) (srfi 149))
                        (write (let-syntax ((my-append (syntax-rules () ((my-append (a ...) ...) '(a ... ...))))) (my-append (1 2 3) (4 5 6))))
                        (write (let-syntax ((foo (syntax-rules () ((foo (a b ...) ...) '(((a b) ...) ...))))) (foo (bar 1 2) (baz 3 4))))
                        (write (let-syntax ((m (syntax-rules () ((_ (x ...) ((y ...) ...)) '(((x y) ...) ...))))) (m (1 2) ((a b) (c)))))"""));
    }

    // ------------------------------------------------------------------------------------------
    // SRFI 251: groups of definitions in bodies (D14, "Groups of definitions")

    /** Every name of SRFI 251's library, which exports nothing: no {@code srfi-251} feature (D21). */
    @Test
    public void srfi251Library() {
        for (String name : List.of("(srfi 251)", "(srfi 251 body-mixtures)", "(srfi :251)", "(srfi :251 body-mixtures)", "(srfi body-mixtures)")) {
            assertEquals(name, "yes#f", run("(import (scheme base) (scheme write) " + name + ")\n" +
                            "(write (cond-expand ((library (srfi 251)) 'yes) (else 'no)))\n(write (memq 'srfi-251 (features)))"));
        }
    }

    /** SRFI 251's examples: the first, an error in 251, keeps D14's meaning (the whole body's x). */
    @Test
    public void srfi251Examples() {
        String prefix = "(import (scheme base) (scheme write) (srfi 251))\n";
        assertEquals("the result is: 42", run(prefix + """
                        (let ((x 0))
                          (display "the result is")
                          (define (foo) x)
                          (display ": ")
                          (define x 42)
                          (display (foo)))"""));
        assertEquals("the result is: 42", run(prefix + """
                        (let ((x 0))
                          (display "the result is")
                          (define (foo) x)
                          (define x 42)
                          (display ": ")
                          (display (foo)))"""));
        assertEquals("the result is: 0", run(prefix + """
                        (let ((x 0))
                          (display "the result is")
                          (define (foo) x)
                          (display ": ")
                          (define xx 42)
                          (display (foo)))"""));
        assertEquals("the result is: 0", run(prefix + """
                        (let ((x 0))
                          (define-syntax define-thunk
                            (syntax-rules ()
                              ((_ i v) (define (i) v))))
                          (display "the result is")
                          (display ": ")
                          (define xx 42)
                          (define-thunk foo x)
                          (display (foo)))"""));
    }

    /**
     * A group that defines again what an earlier group defined starts a scope nested in the
     * earlier's (251's T), with or without an import, where D14 had a duplicate definition: the
     * earlier groups and the expressions between keep the earlier binding.
     */
    @Test
    public void redefinitionNestsTheGroupsScope() {
        String prefix = "(import (scheme base) (scheme write))\n";
        assertEquals("hi 2", run(prefix + "(let () (define x 1) (display \"hi \") (define x 2) (display x))"));
        assertEquals("1 2 1", run(prefix + """
                        (let ()
                          (define x 1)
                          (define (get) x)
                          (display x)
                          (define x 2)
                          (display " ")
                          (display x)
                          (display " ")
                          (display (get)))"""));
        // The whole group is nested, not only the redefinition: its procedures see its x.
        assertEquals("2", run(prefix + """
                        (define (f)
                          (define x 1)
                          (car '(0))
                          (define (g) (h))
                          (define (h) x)
                          (define x 2)
                          (g))
                        (write (f))"""));
        // Keywords, macro-made definitions, begin, define-values and define-record-type.
        assertEquals("12", run(prefix + """
                        (let ()
                          (define-syntax m (syntax-rules () ((_) 1)))
                          (display (m))
                          (define-syntax m (syntax-rules () ((_) 2)))
                          (display (m)))"""));
        assertEquals("(a b)", run(prefix + """
                        (let ()
                          (define-syntax def (syntax-rules () ((_ i v) (define i v))))
                          (def x 'a)
                          (define y x)
                          (set! y (list y))
                          (def x 'b)
                          (write (append y (list x))))"""));
        assertEquals("(1 2 3 4)", run(prefix + """
                        (let ()
                          (define-values (a b) (values 1 0))
                          (define acc '())
                          (set! acc (list a))
                          (begin (define-values (a b) (values 2 3)) (define c 4))
                          (write (append acc (list a b c))))"""));
        assertEquals("p2", run(prefix + """
                        (let ()
                          (define-record-type p (make-p) p?)
                          (display 'p)
                          (define-record-type p (make-p x) p? (x p-x))
                          (display (p-x (make-p 2))))"""));
        // A variable defined again as a keyword.
        assertEquals("ab", run(prefix + """
                        (let ()
                          (define k 'a)
                          (display k)
                          (define-syntax k (syntax-rules () ((_) 'b)))
                          (display (k)))"""));
    }

    /** Every form with a body: lambda, the let forms, case-lambda, parameterize, let-syntax, guard. */
    @Test
    public void redefinitionInEveryBody() {
        String prefix = "(import (scheme base) (scheme case-lambda) (scheme write))\n";
        String body = "(define x 1) (display x) (define x 2) (display x)";
        for (String form : List.of("((lambda () " + body + "))", "(let () " + body + ")", "(let* () " + body + ")", "(letrec () " + body + ")",
                        "(letrec* () " + body + ")", "(let-values () " + body + ")", "(let*-values () " + body + ")", "(let loop () " + body + ")",
                        "((case-lambda (() " + body + ")))", "(parameterize () " + body + ")", "(let-syntax () " + body + ")",
                        "(letrec-syntax () " + body + ")", "(guard (e (#t 'no)) " + body + ")", "(begin (define (f) " + body + ") (f))")) {
            assertEquals(form, "12", run(prefix + form));
        }
    }

    /** Two definitions in one group stay a duplicate, in the first group and in a nested one. */
    @Test
    public void duplicateInOneGroup() {
        String prefix = "(import (scheme base) (scheme write))\n";
        assertSyntaxError(prefix + "(let () (define x 1) (define x 2) x)", "duplicate definition of x");
        assertSyntaxError(prefix + "(let () (define x 1) (display x) (define x 2) (define y 3) (define x 4) x)", "duplicate definition of x");
        assertSyntaxError(prefix + "(let () (define x 1) (display x) (define x 2) (display x) (define x 3))",
                        "a body needs at least one expression after its last definition");
    }

    /** An error in a nested group names its line; the top level is not a body (251). */
    @Test
    public void nestedGroupsSourceLocations() {
        PolyglotException e = error("""
                        (import (scheme base) (scheme write))
                        (let ()
                          (define x 1)
                          (display x)
                          (define x 'two)
                          (car x))""");
        assertEquals(e.getMessage(), 6, e.getSourceLocation().getStartLine());
        assertEquals("12", run("(import (scheme base) (scheme write))\n(define x 1) (display x) (define x 2) (display x)"));
    }

    /**
     * Rule 4: 20,000 groups that each define x again, each a body nested in the one before, recurse
     * in no Java, and the rest of the body gets each scope as it is taken, not copied per group.
     */
    @Test
    public void manyGroupsDoNotRecurse() {
        int groups = 20_000;
        StringBuilder program = new StringBuilder("(import (scheme base) (scheme write))\n(let () (define n 0) (define x 0)\n");
        for (int i = 0; i < groups; i++) {
            program.append("(set! n (+ n 1)) (define x n)\n");
        }
        program.append("(write (list n x)))");
        assertEquals("(20000 20000)", run(program.toString()));
    }
}
