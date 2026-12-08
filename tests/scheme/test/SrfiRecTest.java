package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.Value;
import org.junit.Test;

/**
 * M15-52: the records, conditions and boxes group's libraries (AGENTS.md "Areas", REC) by their
 * names (design.md D21, "Library names"): SRFI 111 with 195, 161, 189 and 222. And SRFI 111's and
 * 195's boxes, one Java value (design.md D21, "Boxes"; SrfiRecPrimitives): the bindings the two
 * libraries share, the value's type, printing, equality and interop, and the primitives' messages.
 * What the libraries do otherwise is tested by their tests (tests/srfi-ours/111, 195 and 189,
 * tests/srfi/161 and 222, tests/diff/srfi-111-boxes.scm), which the SRFI targets run.
 */
public class SrfiRecTest {

    private static final String SCHEME = "scheme";

    /** SRFI 111, Boxes (mnemonic: boxes). */
    private static final List<String> SRFI_111 = List.of("(srfi 111)", "(srfi 111 boxes)", "(srfi :111)", "(srfi :111 boxes)", "(srfi srfi-111)", "(srfi boxes-111)",
                    "(srfi boxes)");

    /** SRFI 195, Multiple-value boxes (mnemonic: multiple-value-boxes). */
    private static final List<String> SRFI_195 = List.of("(srfi 195)", "(srfi 195 multiple-value-boxes)", "(srfi :195)", "(srfi :195 multiple-value-boxes)",
                    "(srfi srfi-195)", "(srfi multiple-value-boxes-195)", "(srfi multiple-value-boxes)");

    /** SRFI 161, Unifiable boxes: no mnemonic name. */
    private static final List<String> SRFI_161 = List.of("(srfi 161)", "(srfi :161)", "(srfi srfi-161)");

    /** SRFI 189, Maybe and Either (mnemonic: maybe-and-either). */
    private static final List<String> SRFI_189 = List.of("(srfi 189)", "(srfi 189 maybe-and-either)", "(srfi :189)", "(srfi :189 maybe-and-either)", "(srfi srfi-189)",
                    "(srfi maybe-and-either-189)", "(srfi maybe-and-either)");

    /** SRFI 222, Compound objects (mnemonic: compound-objects). */
    private static final List<String> SRFI_222 = List.of("(srfi 222)", "(srfi 222 compound-objects)", "(srfi :222)", "(srfi :222 compound-objects)", "(srfi srfi-222)",
                    "(srfi compound-objects-222)", "(srfi compound-objects)");

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    /**
     * An import of every form, each also prefixed: R7RS §5.2 makes an identifier imported twice
     * with different bindings an error, so the program runs only if every form gives the same.
     */
    private static String imports(List<String> names, String binding) {
        StringBuilder imports = new StringBuilder("(import (scheme base) (scheme write)");
        StringBuilder same = new StringBuilder("(display (list");
        for (int i = 0; i < names.size(); i++) {
            imports.append(' ').append(names.get(i)).append(" (prefix ").append(names.get(i)).append(" p").append(i).append(":)");
            same.append(" (eq? ").append(binding).append(" p").append(i).append(':').append(binding).append(')');
        }
        return imports.append(")\n").toString() + same.append("))\n");
    }

    private static String allTrue(int n) {
        return "(" + String.join(" ", Collections.nCopies(n, "#t")) + ")";
    }

    @Test
    public void srfi111ByEveryName() {
        assertEquals(allTrue(SRFI_111.size()), run(imports(SRFI_111, "unbox")));
    }

    @Test
    public void srfi195ByEveryName() {
        assertEquals(allTrue(SRFI_195.size()), run(imports(SRFI_195, "unbox-value")));
    }

    @Test
    public void srfi161ByEveryName() {
        assertEquals(allTrue(SRFI_161.size()), run(imports(SRFI_161, "ubox-ref")));
    }

    @Test
    public void srfi189ByEveryName() {
        assertEquals(allTrue(SRFI_189.size()), run(imports(SRFI_189, "maybe-bind")));
    }

    @Test
    public void srfi222ByEveryName() {
        assertEquals(allTrue(SRFI_222.size()), run(imports(SRFI_222, "compound-ref")));
    }

    /**
     * (srfi 111)'s four names are (srfi 195)'s, as SRFI 195 asks ("the bindings that are exported by
     * both SRFIs have to be the same"), so a program imports both.
     */
    @Test
    public void srfi111And195ShareTheirBindings() {
        assertEquals("(#t #t #t #t) (1 2)", run("""
                        (import (scheme base) (scheme write) (srfi 111) (srfi 195) (prefix (srfi 111) a:))
                        (display (list (eq? a:box box) (eq? a:box? box?) (eq? a:unbox unbox) (eq? a:set-box! set-box!)))
                        (display " ")
                        (display (call-with-values (lambda () (unbox (a:box 1 2))) list))
                        """));
    }

    /**
     * A box is a value of its own type: printed without its contents, equal? only when eqv? (as a
     * record), and a meta object to interop, opaque.
     */
    @Test
    public void boxesAreValuesOfTheirOwn() {
        assertEquals("#<box> #<box> (#t #f #f #f #f #f) (#t #f #t)\n", run("""
                        (import (scheme base) (scheme write) (srfi 195))
                        (define b (box 1))
                        (write b) (display " ") (write (box 1 2)) (display " ")
                        (write (list (box? b) (procedure? b) (vector? b) (pair? b) (box? (vector 1)) (box? 1)))
                        (display " ")
                        (write (list (equal? b b) (equal? (box 1) (box 1)) (equal? (vector b) (vector b))))
                        (newline)
                        """));
        try (Context context = Context.newBuilder(SCHEME).build()) {
            Value box = context.eval(SCHEME, "(import (scheme base) (srfi 111)) (box '(1 2))");
            assertEquals("box", box.getMetaObject().getMetaSimpleName());
            assertEquals("#<box>", box.toString());
            assertTrue(box.getMetaObject().isMetaInstance(box));
            assertFalse(box.hasArrayElements());
            assertFalse(box.hasMembers());
            assertFalse(box.canExecute());
            // A box of several values gives them as values does: an array to interop.
            Value values = context.eval(SCHEME, "(import (scheme base) (srfi 195)) (unbox (box 1 2 3))");
            assertEquals(3, values.getArraySize());
            assertEquals(2, values.getArrayElement(1).asInt());
        }
    }

    /** The primitives' errors name the procedure the library exports, and what is wrong. */
    @Test
    public void boxErrors() {
        assertEquals("""
                        ("unbox: argument 1 is not a box" 5)
                        ("set-box!: argument 1 is not a box" (1))
                        ("set-box!: the box holds 2 values, not 1" #<box>)
                        ("set-box!: the box holds 1 value, not 0" #<box>)
                        ("box-arity: argument 1 is not a box" #(1))
                        ("unbox-value: argument 2 is not an index from 0 to 1" 2)
                        ("unbox-value: argument 2 is not an index (the range is empty)" 0)
                        ("set-box-value!: argument 2 is not an index from 0 to 0" 1.0)
                        ("set-box-value!: argument 1 is not a box" a)
                        ("set-box!: expected at least 1 argument, got 0")
                        """, run("""
                        (import (scheme base) (scheme write) (srfi 195))
                        (define-syntax message
                          (syntax-rules ()
                            ((_ e) (begin (write (guard (x ((error-object? x) (cons (error-object-message x) (error-object-irritants x))))
                                                   e 'no-error))
                                          (newline)))))
                        (message (unbox 5))
                        (message (set-box! '(1) 2))
                        (message (set-box! (box 1 2) 3))
                        (message (set-box! (box 1)))
                        (message (box-arity #(1)))
                        (message (unbox-value (box 1 2) 2))
                        (message (unbox-value (box) 0))
                        (message (set-box-value! (box 1) 1.0 'x))
                        (message (set-box-value! 'a 0 'x))
                        (message (set-box!))
                        """));
    }
}
