package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.Engine;
import org.junit.Test;

/**
 * M15-35: the numbers and bits group's libraries (AGENTS.md "Areas", NUM), SRFI 27, by its names
 * (design.md D21, "Library names"), and its core generator, MRG32k3a, Java primitives
 * (SrfiNumPrimitives; design.md D21, "Random sources"): its first values from the sample's initial
 * state are the sample implementation's, a state read and set back gives the same values again,
 * each context has its own default-random-source, and the primitives check what they're given. What
 * the library does otherwise is tested by its tests (tests/srfi/27, tests/srfi-ours/27), which the
 * SRFI targets run.
 */
public class SrfiNumTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 27, Sources of Random Bits (mnemonic: random-bits). */
    private static final List<String> SRFI_27 = List.of("(srfi 27)", "(srfi 27 random-bits)", "(srfi :27)", "(srfi :27 random-bits)", "(srfi srfi-27)",
                    "(srfi random-bits-27)", "(srfi random-bits)");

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

    @Test
    public void srfi27ByEveryName() {
        assertEquals("(" + String.join(" ", Collections.nCopies(SRFI_27.size(), "#t")) + ")", run(imports(SRFI_27, "random-integer")));
    }

    private static final String SAMPLE_STATE = "(lecuyer-mrg32k3a 1062452522 2961816100 342112271 2854655037 3321940838 3542344109)";

    /**
     * MRG32k3a's first values from the sample's initial state, as the sample implementation gives
     * them (reference/mrg32k3a-a.scm over reference/mrg32k3a.scm, run under chibi-scheme): the
     * generator's own values (integers below m1), integers below a smaller range, and reals, which
     * are (x + 1)/(m1 + 1) as IEEE arithmetic rounds the sample's formula.
     */
    @Test
    public void firstValuesAreTheSamples() {
        assertEquals(SAMPLE_STATE + "\n(3682515679 1235431594 3153466241 3505573954 1436636278)\n(857595 287711 734388 816388 334568)\n" +
                        "(0.8574025375628211 0.2876463473845367 0.7342236104231586 0.8162050798467028 0.33449296573515447)\n",
                        run("""
                                        (import (scheme base) (scheme write) (srfi 27))
                                        (define (draw rand n . args)
                                          (let loop ((i 0) (acc '())) (if (= i n) (reverse acc) (loop (+ i 1) (cons (apply rand args) acc)))))
                                        (write (random-source-state-ref (make-random-source))) (newline)
                                        (write (draw (random-source-make-integers (make-random-source)) 5 4294967087)) (newline)
                                        (write (draw random-integer 5 1000000)) (newline)
                                        (write (draw (random-source-make-reals (make-random-source)) 5)) (newline)
                                        """));
    }

    /** A source's state, read and set back, gives the same values again, also on another source. */
    @Test
    public void stateSetBackGivesTheSameValues() {
        assertEquals("#t #t #t #t", run("""
                        (import (scheme base) (scheme write) (srfi 27))
                        (define (draw rand n . args)
                          (let loop ((i 0) (acc '())) (if (= i n) (reverse acc) (loop (+ i 1) (cons (apply rand args) acc)))))
                        (define s (make-random-source))
                        (random-source-pseudo-randomize! s 7 11)
                        (define ints (random-source-make-integers s))
                        (define reals (random-source-make-reals s))
                        (define state (random-source-state-ref s))
                        (define a (list (draw ints 100 1000) (draw reals 100) (draw ints 10 (expt 10 40))))
                        (random-source-state-set! s state)
                        (define b (list (draw ints 100 1000) (draw reals 100) (draw ints 10 (expt 10 40))))
                        (define t (make-random-source))
                        (random-source-state-set! t state)
                        (define c (list (draw (random-source-make-integers t) 100 1000) (draw (random-source-make-reals t) 100)
                                        (draw (random-source-make-integers t) 10 (expt 10 40))))
                        (random-source-randomize! s)
                        (define randomized (random-source-state-ref s))
                        (define d (draw ints 100 1000))
                        (random-source-state-set! s randomized)
                        (display (list (equal? a b) (equal? a c) (equal? d (draw ints 100 1000)) (not (equal? (car a) d))))
                        """).replaceAll("[()]", ""));
    }

    /**
     * Each context has its own default-random-source, in the sample's initial state, though the
     * contexts share an engine: drawing in one leaves the other's where it was.
     */
    @Test
    public void defaultRandomSourcePerContext() {
        String program = """
                        (import (scheme base) (scheme write) (srfi 27))
                        (write (list (random-integer 1000000) (random-integer 1000000)))
                        """;
        try (Engine engine = Engine.newBuilder(SCHEME).build()) {
            ByteArrayOutputStream out1 = new ByteArrayOutputStream();
            ByteArrayOutputStream out2 = new ByteArrayOutputStream();
            try (Context one = Context.newBuilder(SCHEME).engine(engine).out(out1).build();
                            Context two = Context.newBuilder(SCHEME).engine(engine).out(out2).build()) {
                one.eval(SCHEME, program);
                one.eval(SCHEME, program);
                two.eval(SCHEME, program);
            }
            assertEquals("(857595 287711)(734388 816388)", out1.toString(StandardCharsets.UTF_8));
            assertEquals("(857595 287711)", out2.toString(StandardCharsets.UTF_8));
        }
    }

    /** Two runs that randomize draw different values: the state comes from the OS's entropy. */
    @Test
    public void randomizeDrawsFromEntropy() {
        String program = """
                        (import (scheme base) (scheme write) (srfi 27))
                        (random-source-randomize! default-random-source)
                        (write (random-source-state-ref default-random-source))
                        """;
        String first = run(program);
        assertNotEquals(first, run(program));
        assertNotEquals(SAMPLE_STATE, first);
    }

    /**
     * The primitives, called by their own names: what they return, and their errors, which name them
     * as (srfi 27) does, its own code their only caller.
     */
    @Test
    public void primitives() {
        assertEquals("""
                        #(1062452522 2961816100 342112271 2854655037 3321940838 3542344109)
                        (0 9 #(1 0 0 1 0 0))
                        (#t #t)
                        (#t #t #t #t)
                        "mrg32k3a-pack-state: argument 1 is not a vector of six numbers that make a state of MRG32k3a"
                        "mrg32k3a-pack-state: argument 1 is not a vector of six numbers that make a state of MRG32k3a"
                        "mrg32k3a-pack-state: argument 1 is not a vector of six numbers that make a state of MRG32k3a"
                        "mrg32k3a-pack-state: argument 1 is not a vector of six numbers that make a state of MRG32k3a"
                        "mrg32k3a-pack-state: argument 1 is not a vector of six numbers that make a state of MRG32k3a"
                        "mrg32k3a-random-integer: argument 1 is not a state of MRG32k3a"
                        "mrg32k3a-random-integer: argument 2 is not an exact integer from 1 to 4294967087"
                        "mrg32k3a-random-integer: argument 2 is not an exact integer from 1 to 4294967087"
                        "mrg32k3a-random-integer: argument 2 is not an exact integer from 1 to 4294967087"
                        "mrg32k3a-random-real: argument 1 is not a state of MRG32k3a"
                        "mrg32k3a-random-real: argument 1 is not a state of MRG32k3a"
                        """, run("""
                        (import (scheme base) (scheme write) (r7rs %primitives))
                        (define-syntax message
                          (syntax-rules ()
                            ((_ e) (begin (write (guard (x ((error-object? x) (error-object-message x))) e 'no-error)) (newline)))))
                        (define initial (vector 1062452522 2961816100 342112271 2854655037 3321940838 3542344109))
                        (define s (%srfi-27-mrg32k3a-pack-state initial))
                        (write s) (newline)
                        ;; A packed state is a copy: stepping it leaves the vector it came from.
                        (define v (vector 1 0 0 1 0 0))
                        (write (list (%srfi-27-mrg32k3a-random-integer (%srfi-27-mrg32k3a-pack-state initial) 1)
                                     (%srfi-27-mrg32k3a-random-integer (%srfi-27-mrg32k3a-pack-state v) 10)
                                     v))
                        (newline)
                        (let* ((x (%srfi-27-mrg32k3a-random-integer s 4294967087)) (y (%srfi-27-mrg32k3a-random-real s)))
                          (write (list (= x 3682515679) (= y (* 0.0000000002328306549295728 (+ 1.0 1235431594))))))
                        (newline)
                        (let ((r (%srfi-27-mrg32k3a-random-state)))
                          (write (list (vector? r) (= 6 (vector-length r))
                                       (let loop ((i 0)) (or (= i 6) (and (exact-integer? (vector-ref r i)) (<= 0 (vector-ref r i))
                                                                          (< (vector-ref r i) (if (< i 3) 4294967087 4294944443))
                                                                          (loop (+ i 1)))))
                                       (not (equal? r (%srfi-27-mrg32k3a-random-state))))))
                        (newline)
                        (message (%srfi-27-mrg32k3a-pack-state (vector 1 2 3 4 5)))
                        (message (%srfi-27-mrg32k3a-pack-state (vector 0 0 0 1 2 3)))
                        (message (%srfi-27-mrg32k3a-pack-state (vector 4294967087 0 0 1 0 0)))
                        (message (%srfi-27-mrg32k3a-pack-state (vector 1 0 0 1 0 1.0)))
                        (message (%srfi-27-mrg32k3a-pack-state 'a))
                        (message (%srfi-27-mrg32k3a-random-integer (vector 1 2 3 4 5) 10))
                        (message (%srfi-27-mrg32k3a-random-integer s 0))
                        (message (%srfi-27-mrg32k3a-random-integer s 4294967088))
                        (message (%srfi-27-mrg32k3a-random-integer s (expt 2 70)))
                        (message (%srfi-27-mrg32k3a-random-real '#(1 2 3 4 5 6)))
                        (message (%srfi-27-mrg32k3a-random-real (vector 1.0 2 3 4 5 6)))
                        """));
    }

    /**
     * The generator's own values, a million of them, through the primitive the JIT compiles: the
     * sample's, checked against the recursion computed here in exact integers, every 10,000th.
     */
    @Test
    public void aMillionValues() {
        assertEquals("ok", run("""
                        (import (scheme base) (scheme write) (r7rs %primitives))
                        (define m1 4294967087)
                        (define m2 4294944443)
                        (define v (vector 1062452522 2961816100 342112271 2854655037 3321940838 3542344109))
                        (define (step!)
                          (let ((x10 (modulo (- (* 1403580 (vector-ref v 1)) (* 810728 (vector-ref v 2))) m1))
                                (x20 (modulo (- (* 527612 (vector-ref v 3)) (* 1370589 (vector-ref v 5))) m2)))
                            (vector-set! v 2 (vector-ref v 1)) (vector-set! v 1 (vector-ref v 0)) (vector-set! v 0 x10)
                            (vector-set! v 5 (vector-ref v 4)) (vector-set! v 4 (vector-ref v 3)) (vector-set! v 3 x20)
                            (modulo (- x10 x20) m1)))
                        (define s (%srfi-27-mrg32k3a-pack-state (vector-copy v)))
                        (let loop ((i 0))
                          (cond ((= i 1000000) (display "ok"))
                                ((= (%srfi-27-mrg32k3a-random-integer s m1) (step!)) (loop (+ i 1)))
                                (else (write (list 'differ i)))))
                        """));
    }
}
