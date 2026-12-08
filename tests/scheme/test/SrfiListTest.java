package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.junit.Test;

/**
 * M15-10: the lists group's libraries (AGENTS.md "Areas", LIST), SRFI 116 and 101, by their names
 * (design.md D21, "Library names"), and SRFI 101's bindings that mean other things than R7RS's: a
 * program that imports (srfi 101) and (scheme base) without excluding them gets a syntax error
 * naming one (R7RS section 5.2), and runs once it excludes or renames them. What the libraries do
 * is tested by their tests (tests/srfi/116, tests/srfi/101, tests/srfi-ours), which the SRFI
 * targets run.
 */
public class SrfiListTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 116, Immutable List Library (mnemonic: immutable-lists). */
    private static final List<String> SRFI_116 = List.of("(srfi 116)", "(srfi 116 immutable-lists)", "(srfi :116)", "(srfi :116 immutable-lists)",
                    "(srfi srfi-116)", "(srfi immutable-lists-116)", "(srfi immutable-lists)");

    /** Every form that names SRFI 101, Purely Functional Random-Access Pairs and Lists. */
    private static final List<String> SRFI_101 = List.of("(srfi 101)", "(srfi 101 random-access-lists)", "(srfi :101)", "(srfi :101 random-access-lists)",
                    "(srfi srfi-101)", "(srfi random-access-lists-101)", "(srfi random-access-lists)");

    /** The names (srfi 101) and (scheme base) both export, with different bindings. */
    private static final Set<String> SHARED_101 = Set.of("quote", "pair?", "cons", "car", "cdr", "caar", "cadr", "cdar", "cddr", "list?", "list", "make-list",
                    "length", "append", "reverse", "list-tail", "list-ref", "map", "for-each");

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    private static String error(String program) {
        try {
            run(program);
        } catch (PolyglotException e) {
            return e.getMessage();
        }
        fail("no error: " + program);
        return null;
    }

    /**
     * An import of every form, each also prefixed: R7RS §5.2 makes an identifier imported twice
     * with different bindings an error, so the program runs only if every form gives the same.
     */
    private static String imports(List<String> names, String binding) {
        StringBuilder imports = new StringBuilder("(import (only (scheme base) eq? list) (scheme write)");
        StringBuilder same = new StringBuilder("(display (list");
        for (int i = 0; i < names.size(); i++) {
            imports.append(" (prefix ").append(names.get(i)).append(" p").append(i).append(":)");
            same.append(" (eq? p0:").append(binding).append(" p").append(i).append(':').append(binding).append(')');
        }
        return imports.append(")\n").toString() + same.append("))\n");
    }

    private static String allTrue(int n) {
        return "(" + String.join(" ", Collections.nCopies(n, "#t")) + ")";
    }

    @Test
    public void srfi116ByEveryName() {
        assertEquals(allTrue(SRFI_116.size()), run(imports(SRFI_116, "ipair")));
    }

    @Test
    public void srfi101ByEveryName() {
        assertEquals(allTrue(SRFI_101.size()), run(imports(SRFI_101, "list-set")));
    }

    /** SRFI 116's names are all its own, so it imports beside (scheme base) with nothing excluded. */
    @Test
    public void srfi116BesideSchemeBase() {
        assertEquals("(1 2 3)", run("(import (scheme base) (scheme write) (srfi 116)) (write (ilist->list (ilist 1 2 3)))"));
    }

    /**
     * plan.md M15-10's "Done when": (srfi 101) and (scheme base) both export pair?, cons, car, quote
     * and the rest with different bindings, so importing both without except is R7RS §5.2's error,
     * a syntax error naming one of them; null?, which (srfi 101) re-exports from R7RS, is not one.
     */
    @Test
    public void srfi101WithSchemeBaseIsASyntaxError() {
        for (String program : List.of("(import (scheme base) (srfi 101))", "(import (srfi 101) (scheme base))", "(import (scheme base) (srfi random-access-lists))")) {
            String e = error(program);
            assertTrue(e, e.contains("syntax error"));
            Matcher m = Pattern.compile("imports (\\S+) twice, with different bindings").matcher(e);
            assertTrue(e, m.find());
            assertTrue(e, SHARED_101.contains(m.group(1)));
        }
        String e = error("(import (except (scheme base) quote pair? cons car cdr caar cadr cdar cddr list? list make-list length append reverse list-tail list-ref map) (srfi 101))");
        assertTrue(e, e.contains("imports for-each twice, with different bindings"));
    }

    /** Excluded or renamed, (scheme base)'s names give way to (srfi 101)'s, quote among them. */
    @Test
    public void srfi101WithSchemeBaseExcluded() {
        assertEquals("(#t 3 c #f)", run("""
                        (import (except (scheme base) quote pair? cons car cdr caar cadr cdar cddr list? list make-list length
                                        append reverse list-tail list-ref map for-each)
                                (rename (only (scheme base) pair? list) (pair? r7:pair?) (list r7:list))
                                (scheme write)
                                (srfi 101))
                        (write (r7:list (pair? '(a b c)) (length '(a b c)) (list-ref '(a b c) 2) (r7:pair? '(a))))
                        """));
        assertEquals("(#t #t)", run("""
                        (import (rename (scheme base) (null? r7:null?) (list r7:list)) (scheme write) (prefix (srfi 101) ra:))
                        (write (r7:list (eq? ra:null? r7:null?) (ra:null? (ra:cdr (ra:list 1)))))
                        """));
    }
}
