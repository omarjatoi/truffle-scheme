package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.BiConsumer;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.Engine;
import org.graalvm.polyglot.Value;
import org.junit.Assume;
import org.junit.Test;

/**
 * M15-35: the numbers and bits group's libraries (AGENTS.md "Areas", NUM), SRFI 27, by its names
 * (design.md D21, "Library names"), and its core generator, MRG32k3a, Java primitives
 * (SrfiNumPrimitives; design.md D21, "Random sources"): its first values from the sample's initial
 * state are the sample implementation's, a state read and set back gives the same values again,
 * each context has its own default-random-source, and the primitives check what they're given. What
 * the library does otherwise is tested by its tests (tests/srfi/27, tests/srfi-ours/27), which the
 * SRFI targets run.
 *
 * <p>
 * M15-31: SRFI 151 and 60 by their names, (srfi 60)'s re-exports (srfi 151)'s bindings, and each of
 * SRFI 151's Java primitives (SrfiNumPrimitives) agrees with BigInteger at the fixnum range's ends,
 * past them and on bignums of both signs, interpreted and compiled, its result demoted to a fixnum
 * when it fits and never wrapped.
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

    // ---- SRFI 151 ------------------------------------------------------------------------------

    /** Every form that names SRFI 151, Bitwise Operations (mnemonic: bitwise-operations). */
    private static final List<String> SRFI_151 = List.of("(srfi 151)", "(srfi 151 bitwise-operations)", "(srfi :151)", "(srfi :151 bitwise-operations)",
                    "(srfi srfi-151)", "(srfi bitwise-operations-151)", "(srfi bitwise-operations)");

    /** Every form that names SRFI 60, Integers as Bits (mnemonics: integer-bits, integers-bits). */
    private static final List<String> SRFI_60 = List.of("(srfi 60)", "(srfi 60 integer-bits)", "(srfi :60)", "(srfi :60 integer-bits)", "(srfi srfi-60)",
                    "(srfi integer-bits-60)", "(srfi integer-bits)", "(srfi integers-bits)");

    @Test
    public void srfi151ByEveryName() {
        assertEquals("(" + String.join(" ", Collections.nCopies(SRFI_151.size(), "#t")) + ")", run(imports(SRFI_151, "bitwise-and")));
    }

    @Test
    public void srfi60ByEveryName() {
        assertEquals("(" + String.join(" ", Collections.nCopies(SRFI_60.size(), "#t")) + ")", run(imports(SRFI_60, "logand")));
    }

    /** (srfi 60)'s logand is (srfi 151)'s bitwise-and, one binding (plan.md M15-31). */
    @Test
    public void srfi60ReexportsSrfi151() {
        assertEquals("(#t #t #t)", run("""
                        (import (scheme base) (scheme write) (srfi 151) (prefix (srfi 60) s60:))
                        (write (list (eq? s60:logand bitwise-and) (eq? s60:ash arithmetic-shift) (eq? s60:copy-bit-field bit-field-replace)))
                        """));
    }

    private static BigInteger pow2(int n) {
        return BigInteger.ONE.shiftLeft(n);
    }

    /** Integers at the fixnum range's ends, just past them, and bignums of both signs. */
    private static final List<BigInteger> INTEGERS = List.of(BigInteger.ZERO, BigInteger.ONE, BigInteger.valueOf(-1), BigInteger.TWO, BigInteger.valueOf(-2),
                    BigInteger.valueOf(Integer.MAX_VALUE), BigInteger.valueOf(Integer.MIN_VALUE), BigInteger.valueOf(Long.MAX_VALUE - 1),
                    BigInteger.valueOf(Long.MAX_VALUE), BigInteger.valueOf(Long.MIN_VALUE), BigInteger.valueOf(Long.MIN_VALUE + 1), pow2(63),
                    pow2(63).negate().subtract(BigInteger.ONE), pow2(64).subtract(BigInteger.ONE), pow2(64), pow2(64).negate(),
                    pow2(64).negate().add(BigInteger.ONE), new BigInteger("5555555555555555", 16), new BigInteger("-5555555555555555", 16),
                    pow2(100).subtract(BigInteger.ONE), pow2(100).negate(), pow2(100).negate().subtract(BigInteger.ONE),
                    new BigInteger("-98765432109876543210987654321"));

    private static final List<Integer> SHIFTS = List.of(0, 1, 2, 31, 32, 62, 63, 64, 65, 127, -1, -2, -31, -62, -63, -64, -65, -127, -1000);
    private static final List<Integer> INDEXES = List.of(0, 1, 31, 62, 63, 64, 65, 100, 200);
    private static final List<Integer> STARTS = List.of(0, 1, 31, 62, 63, 64, 100);
    private static final List<Integer> WIDTHS = List.of(0, 1, 31, 62, 63, 64, 65, 101);

    /** One primitive's calls: the Scheme procedure of the arguments' list, each call's arguments, its result. */
    private record Calls(String procedure, List<List<Object>> arguments, List<Object> expected) {
    }

    private static List<Calls> bitwiseCalls() {
        List<Calls> all = new ArrayList<>();
        BiConsumer<String, Map<List<Object>, Object>> add = (procedure, cases) -> all.add(new Calls(procedure, new ArrayList<>(cases.keySet()), new ArrayList<>(cases.values())));
        Map<List<Object>, Object> not = new LinkedHashMap<>();
        Map<List<Object>, Object> count = new LinkedHashMap<>();
        Map<List<Object>, Object> length = new LinkedHashMap<>();
        Map<List<Object>, Object> first = new LinkedHashMap<>();
        Map<List<Object>, Object> and = new LinkedHashMap<>();
        Map<List<Object>, Object> ior = new LinkedHashMap<>();
        Map<List<Object>, Object> xor = new LinkedHashMap<>();
        Map<List<Object>, Object> shift = new LinkedHashMap<>();
        Map<List<Object>, Object> set = new LinkedHashMap<>();
        Map<List<Object>, Object> copy = new LinkedHashMap<>();
        Map<List<Object>, Object> field = new LinkedHashMap<>();
        Map<List<Object>, Object> ifs = new LinkedHashMap<>();
        for (BigInteger x : INTEGERS) {
            not.put(List.of(x), x.not());
            count.put(List.of(x), BigInteger.valueOf(x.bitCount()));
            length.put(List.of(x), BigInteger.valueOf(x.bitLength()));
            first.put(List.of(x), BigInteger.valueOf(x.getLowestSetBit()));
            for (BigInteger y : INTEGERS) {
                and.put(List.of(x, y), x.and(y));
                ior.put(List.of(x, y), x.or(y));
                xor.put(List.of(x, y), x.xor(y));
            }
            for (int c : SHIFTS) {
                shift.put(List.of(x, BigInteger.valueOf(c)), c >= 0 ? x.shiftLeft(c) : x.shiftRight(-c));
            }
            for (int k : INDEXES) {
                set.put(List.of(BigInteger.valueOf(k), x), x.testBit(k));
                copy.put(List.of(BigInteger.valueOf(k), x, true), x.setBit(k));
                copy.put(List.of(BigInteger.valueOf(k), x, false), x.clearBit(k));
            }
            for (int s : STARTS) {
                for (int w : WIDTHS) {
                    field.put(List.of(x, BigInteger.valueOf(s), BigInteger.valueOf(s + w)), x.shiftRight(s).and(pow2(w).subtract(BigInteger.ONE)));
                }
            }
        }
        List<BigInteger> some = INTEGERS.subList(4, 16);
        for (BigInteger m : some) {
            for (BigInteger i : some) {
                for (BigInteger j : some) {
                    ifs.put(List.of(m, i, j), m.and(i).or(m.not().and(j)));
                }
            }
        }
        add.accept("(lambda (a) (bitwise-not (car a)))", not);
        add.accept("(lambda (a) (bit-count (car a)))", count);
        add.accept("(lambda (a) (integer-length (car a)))", length);
        add.accept("(lambda (a) (first-set-bit (car a)))", first);
        add.accept("(lambda (a) (bitwise-and (car a) (cadr a)))", and);
        add.accept("(lambda (a) (bitwise-ior (car a) (cadr a)))", ior);
        add.accept("(lambda (a) (bitwise-xor (car a) (cadr a)))", xor);
        add.accept("(lambda (a) (arithmetic-shift (car a) (cadr a)))", shift);
        add.accept("(lambda (a) (bit-set? (car a) (cadr a)))", set);
        add.accept("(lambda (a) (copy-bit (car a) (cadr a) (caddr a)))", copy);
        add.accept("(lambda (a) (bit-field (car a) (cadr a) (caddr a)))", field);
        add.accept("(lambda (a) (bitwise-if (car a) (cadr a) (caddr a)))", ifs);
        return all;
    }

    private static String datum(Object x) {
        return x instanceof Boolean b ? (b ? "#t" : "#f") : x.toString();
    }

    /**
     * Each of SRFI 151's primitives on the integers above agrees with BigInteger, its result a
     * fixnum (a long to interop) when it fits in a long and a bignum when it doesn't: demoted, and
     * never wrapped. Each primitive is called at a call site of its own, in a loop over its calls,
     * so the compiled code runs its fixnum specialization and its fallback both.
     */
    private static void bitwiseAgreesWithBigInteger(Context.Builder builder) {
        List<Calls> calls = bitwiseCalls();
        StringBuilder program = new StringBuilder("""
                        (import (scheme base) (scheme cxr) (srfi 151))
                        (define (run f args)
                          (let loop ((args args) (acc '()))
                            (if (null? args) (list->vector (reverse acc)) (loop (cdr args) (cons (f (car args)) acc)))))
                        (vector
                        """);
        for (Calls c : calls) {
            program.append(" (run ").append(c.procedure()).append(" '(");
            for (List<Object> arguments : c.arguments()) {
                program.append('(');
                for (Object a : arguments) {
                    program.append(datum(a)).append(' ');
                }
                program.append(')');
            }
            program.append("))\n");
        }
        program.append(")\n");
        List<String> failures = new ArrayList<>();
        try (Context context = builder.out(new ByteArrayOutputStream()).build()) {
            Value results = context.eval(SCHEME, program.toString());
            for (int p = 0; p < calls.size(); p++) {
                Calls c = calls.get(p);
                Value got = results.getArrayElement(p);
                for (int i = 0; i < c.arguments().size(); i++) {
                    Object expected = c.expected().get(i);
                    Value r = got.getArrayElement(i);
                    boolean ok;
                    if (expected instanceof Boolean b) {
                        ok = r.isBoolean() && r.asBoolean() == b;
                    } else {
                        BigInteger e = (BigInteger) expected;
                        ok = e.bitLength() < Long.SIZE ? r.fitsInLong() && r.asLong() == e.longValue() : !r.fitsInLong() && r.fitsInBigInteger() && r.asBigInteger().equals(e);
                    }
                    if (!ok) {
                        failures.add(c.procedure() + " of " + c.arguments().get(i) + ": " + r + ", not " + expected);
                    }
                }
            }
        }
        assertTrue(failures.size() + " failures:\n" + String.join("\n", failures.subList(0, Math.min(50, failures.size()))), failures.isEmpty());
    }

    @Test
    public void bitwiseAgreesWithBigIntegerInterpreted() {
        bitwiseAgreesWithBigInteger(Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("engine.Compilation", "false"));
    }

    /** The same, each procedure compiled on its first call. Skipped where there is no compiler. */
    @Test
    public void bitwiseAgreesWithBigIntegerCompiled() {
        Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option(
                        "engine.BackgroundCompilation", "false");
        try {
            builder.build().close();
        } catch (IllegalArgumentException e) {
            Assume.assumeNoException("no optimizing Truffle runtime", e);
        }
        bitwiseAgreesWithBigInteger(builder);
    }

    // ---- SRFI 143 and 141 ----------------------------------------------------------------------

    /** Every form that names SRFI 143, Fixnums (mnemonic: fixnums). */
    private static final List<String> SRFI_143 = List.of("(srfi 143)", "(srfi 143 fixnums)", "(srfi :143)", "(srfi :143 fixnums)", "(srfi srfi-143)",
                    "(srfi fixnums-143)", "(srfi fixnums)");

    /** Every form that names SRFI 141, Integer division (mnemonic: integer-division). */
    private static final List<String> SRFI_141 = List.of("(srfi 141)", "(srfi 141 integer-division)", "(srfi :141)", "(srfi :141 integer-division)",
                    "(srfi srfi-141)", "(srfi integer-division-141)", "(srfi integer-division)");

    @Test
    public void srfi143ByEveryName() {
        assertEquals("(" + String.join(" ", Collections.nCopies(SRFI_143.size(), "#t")) + ")", run(imports(SRFI_143, "fx+")));
    }

    @Test
    public void srfi141ByEveryName() {
        assertEquals("(" + String.join(" ", Collections.nCopies(SRFI_141.size(), "#t")) + ")", run(imports(SRFI_141, "ceiling/")));
    }

    /** (srfi 141)'s floor and truncate families are R7RS's bindings, and fx-width is 64. */
    @Test
    public void srfi141ReexportsR7rsAndFxWidth() {
        assertEquals("(#t #t #t #t #t #t 64 9223372036854775807 -9223372036854775808)", run("""
                        (import (scheme base) (scheme write) (prefix (srfi 141) s141:) (srfi 143))
                        (write (list (eq? s141:floor/ floor/) (eq? s141:floor-quotient floor-quotient)
                                     (eq? s141:floor-remainder floor-remainder) (eq? s141:truncate/ truncate/)
                                     (eq? s141:truncate-quotient truncate-quotient)
                                     (eq? s141:truncate-remainder truncate-remainder)
                                     fx-width fx-greatest fx-least))
                        """));
    }

    private static final BigInteger LONG_MIN = BigInteger.valueOf(Long.MIN_VALUE);
    private static final BigInteger LONG_MAX = BigInteger.valueOf(Long.MAX_VALUE);
    private static final BigInteger TWO_64 = pow2(64);

    /** Fixnums at the range's ends and between, and the two integers just past it. */
    private static final List<BigInteger> FIXNUMS = List.of(BigInteger.ZERO, BigInteger.ONE, BigInteger.valueOf(-1), BigInteger.TWO, BigInteger.valueOf(-2),
                    BigInteger.valueOf(3), BigInteger.valueOf(-7), BigInteger.valueOf(Integer.MAX_VALUE), BigInteger.valueOf(Integer.MIN_VALUE), pow2(32),
                    BigInteger.valueOf(3037000499L), BigInteger.valueOf(3037000500L), BigInteger.valueOf(-3037000500L),
                    new BigInteger("5555555555555555", 16), new BigInteger("-5555555555555555", 16), pow2(62), pow2(62).negate(), LONG_MAX.subtract(BigInteger.ONE),
                    LONG_MAX, LONG_MIN, LONG_MIN.add(BigInteger.ONE), pow2(63), LONG_MIN.subtract(BigInteger.ONE));

    private static final List<Integer> FX_SHIFTS = List.of(0, 1, 2, 31, 62, 63, 64, 100, -1, -2, -62, -63, -64);
    private static final List<Integer> FX_INDEXES = List.of(-1, 0, 1, 31, 62, 63, 64, 100);
    private static final List<Integer> FX_STARTS = List.of(0, 1, 31, 62, 63, 64, 100);
    private static final List<Integer> FX_WIDTHS = List.of(0, 1, 2, 31, 62, 63, 64, 65, 100);
    private static final List<Integer> FX_COUNTS = List.of(0, 1, -1, 63, -65, 1000);

    private static boolean isFixnum(BigInteger x) {
        return x.compareTo(LONG_MIN) >= 0 && x.compareTo(LONG_MAX) <= 0;
    }

    /** The written result, or "error" where SRFI 143's fixnum rule makes it an error. */
    private static String fx(BigInteger r) {
        return isFixnum(r) ? r.toString() : "error";
    }

    private static String bool(boolean b) {
        return b ? "#t" : "#f";
    }

    /** SRFI 141's balanced/ of n by 2^64, as SRFI 143's carries return it: "(r q)". */
    private static String carry(BigInteger s) {
        BigInteger r = s.mod(TWO_64);
        if (r.compareTo(LONG_MAX) > 0) {
            r = r.subtract(TWO_64);
        }
        return "(" + r + " " + s.subtract(r).divide(TWO_64) + ")";
    }

    private static BigInteger mask(int width) {
        return pow2(width).subtract(BigInteger.ONE);
    }

    /** SRFI 151's bit-field-rotate, in BigInteger. */
    private static BigInteger rotate(BigInteger n, int count, int start, int end) {
        int width = end - start;
        if (width == 0) {
            return n;
        }
        int c = Math.floorMod(count, width);
        BigInteger field = n.shiftRight(start).and(mask(width));
        BigInteger rotated = field.shiftLeft(c).or(field.shiftRight(width - c)).and(mask(width));
        return n.andNot(mask(width).shiftLeft(start)).or(rotated.shiftLeft(start));
    }

    /** SRFI 151's bit-field-reverse, in BigInteger. */
    private static BigInteger reverse(BigInteger n, int start, int end) {
        int width = end - start;
        BigInteger field = n.shiftRight(start).and(mask(width));
        BigInteger reversed = BigInteger.ZERO;
        for (int b = 0; b < width; b++) {
            if (field.testBit(b)) {
                reversed = reversed.setBit(width - 1 - b);
            }
        }
        return n.andNot(mask(width).shiftLeft(start)).or(reversed.shiftLeft(start));
    }

    /** One procedure's calls: its name, the Scheme procedure of the arguments' list, each call's arguments, its result written. */
    private record Written(String who, String procedure, List<List<Object>> arguments, List<String> expected) {
    }

    private static final class Table {
        final List<Written> all = new ArrayList<>();

        Map<List<Object>, String> add(String who, String procedure) {
            Map<List<Object>, String> cases = new LinkedHashMap<>();
            all.add(new Written(who, procedure, new ArrayList<>(), new ArrayList<>()));
            pending.put(all.size() - 1, cases);
            return cases;
        }

        final Map<Integer, Map<List<Object>, String>> pending = new LinkedHashMap<>();

        List<Written> done() {
            List<Written> out = new ArrayList<>();
            for (int i = 0; i < all.size(); i++) {
                Written w = all.get(i);
                Map<List<Object>, String> cases = pending.get(i);
                out.add(new Written(w.who(), w.procedure(), new ArrayList<>(cases.keySet()), new ArrayList<>(cases.values())));
            }
            return out;
        }
    }

    private static String unary(String who) {
        return "(lambda (a) (" + who + " (car a)))";
    }

    private static String binary(String who) {
        return "(lambda (a) (" + who + " (car a) (cadr a)))";
    }

    private static String ternary(String who) {
        return "(lambda (a) (" + who + " (car a) (cadr a) (caddr a)))";
    }

    private static String values(String call) {
        return "(lambda (a) (call-with-values (lambda () " + call + ") list))";
    }

    /** SRFI 143's procedures on the fixnums above: each result, or "error" by the fixnum rule. */
    private static List<Written> fixnumCalls() {
        Table t = new Table();
        Map<List<Object>, String> neg = t.add("fxneg", unary("fxneg"));
        Map<List<Object>, String> abs = t.add("fxabs", unary("fxabs"));
        Map<List<Object>, String> square = t.add("fxsquare", unary("fxsquare"));
        Map<List<Object>, String> sqrt = t.add("fxsqrt", values("(fxsqrt (car a))"));
        Map<List<Object>, String> not = t.add("fxnot", unary("fxnot"));
        Map<List<Object>, String> count = t.add("fxbit-count", unary("fxbit-count"));
        Map<List<Object>, String> length = t.add("fxlength", unary("fxlength"));
        Map<List<Object>, String> first = t.add("fxfirst-set-bit", unary("fxfirst-set-bit"));
        Map<List<Object>, String> zero = t.add("fxzero?", unary("fxzero?"));
        Map<List<Object>, String> positive = t.add("fxpositive?", unary("fxpositive?"));
        Map<List<Object>, String> negative = t.add("fxnegative?", unary("fxnegative?"));
        Map<List<Object>, String> odd = t.add("fxodd?", unary("fxodd?"));
        Map<List<Object>, String> even = t.add("fxeven?", unary("fxeven?"));
        Map<List<Object>, String> add = t.add("fx+", binary("fx+"));
        Map<List<Object>, String> sub = t.add("fx-", binary("fx-"));
        Map<List<Object>, String> mul = t.add("fx*", binary("fx*"));
        Map<List<Object>, String> quotient = t.add("fxquotient", binary("fxquotient"));
        Map<List<Object>, String> remainder = t.add("fxremainder", binary("fxremainder"));
        Map<List<Object>, String> and = t.add("fxand", binary("fxand"));
        Map<List<Object>, String> ior = t.add("fxior", binary("fxior"));
        Map<List<Object>, String> xor = t.add("fxxor", binary("fxxor"));
        Map<List<Object>, String> max = t.add("fxmax", binary("fxmax"));
        Map<List<Object>, String> min = t.add("fxmin", binary("fxmin"));
        Map<List<Object>, String> eq = t.add("fx=?", binary("fx=?"));
        Map<List<Object>, String> lt = t.add("fx<?", binary("fx<?"));
        Map<List<Object>, String> gt = t.add("fx>?", binary("fx>?"));
        Map<List<Object>, String> le = t.add("fx<=?", binary("fx<=?"));
        Map<List<Object>, String> ge = t.add("fx>=?", binary("fx>=?"));
        Map<List<Object>, String> shift = t.add("fxarithmetic-shift", binary("fxarithmetic-shift"));
        Map<List<Object>, String> left = t.add("fxarithmetic-shift-left", binary("fxarithmetic-shift-left"));
        Map<List<Object>, String> right = t.add("fxarithmetic-shift-right", binary("fxarithmetic-shift-right"));
        Map<List<Object>, String> set = t.add("fxbit-set?", binary("fxbit-set?"));
        Map<List<Object>, String> copy = t.add("fxcopy-bit", ternary("fxcopy-bit"));
        Map<List<Object>, String> field = t.add("fxbit-field", ternary("fxbit-field"));
        Map<List<Object>, String> rev = t.add("fxbit-field-reverse", ternary("fxbit-field-reverse"));
        Map<List<Object>, String> rot = t.add("fxbit-field-rotate", "(lambda (a) (fxbit-field-rotate (car a) (cadr a) (caddr a) (cadddr a)))");
        Map<List<Object>, String> ifs = t.add("fxif", ternary("fxif"));
        Map<List<Object>, String> addCarry = t.add("fx+/carry", values("(fx+/carry (car a) (cadr a) (caddr a))"));
        Map<List<Object>, String> subCarry = t.add("fx-/carry", values("(fx-/carry (car a) (cadr a) (caddr a))"));
        Map<List<Object>, String> mulCarry = t.add("fx*/carry", values("(fx*/carry (car a) (cadr a) (caddr a))"));
        for (BigInteger x : FIXNUMS) {
            boolean ok = isFixnum(x);
            List<Object> a = List.of(x);
            neg.put(a, ok ? fx(x.negate()) : "error");
            abs.put(a, ok ? fx(x.abs()) : "error");
            square.put(a, ok ? fx(x.multiply(x)) : "error");
            sqrt.put(a, ok && x.signum() >= 0 ? "(" + x.sqrt() + " " + x.subtract(x.sqrt().pow(2)) + ")" : "error");
            not.put(a, ok ? x.not().toString() : "error");
            count.put(a, ok ? Integer.toString(x.bitCount()) : "error");
            length.put(a, ok ? Integer.toString(x.bitLength()) : "error");
            first.put(a, ok ? Integer.toString(x.getLowestSetBit()) : "error");
            zero.put(a, ok ? bool(x.signum() == 0) : "error");
            positive.put(a, ok ? bool(x.signum() > 0) : "error");
            negative.put(a, ok ? bool(x.signum() < 0) : "error");
            odd.put(a, ok ? bool(x.testBit(0)) : "error");
            even.put(a, ok ? bool(!x.testBit(0)) : "error");
            for (BigInteger y : FIXNUMS) {
                boolean both = ok && isFixnum(y);
                List<Object> b = List.of(x, y);
                add.put(b, both ? fx(x.add(y)) : "error");
                sub.put(b, both ? fx(x.subtract(y)) : "error");
                mul.put(b, both ? fx(x.multiply(y)) : "error");
                quotient.put(b, both && y.signum() != 0 ? fx(x.divide(y)) : "error");
                remainder.put(b, both && y.signum() != 0 ? fx(x.remainder(y)) : "error");
                and.put(b, both ? x.and(y).toString() : "error");
                ior.put(b, both ? x.or(y).toString() : "error");
                xor.put(b, both ? x.xor(y).toString() : "error");
                max.put(b, both ? x.max(y).toString() : "error");
                min.put(b, both ? x.min(y).toString() : "error");
                eq.put(b, both ? bool(x.compareTo(y) == 0) : "error");
                lt.put(b, both ? bool(x.compareTo(y) < 0) : "error");
                gt.put(b, both ? bool(x.compareTo(y) > 0) : "error");
                le.put(b, both ? bool(x.compareTo(y) <= 0) : "error");
                ge.put(b, both ? bool(x.compareTo(y) >= 0) : "error");
            }
            for (int c : FX_SHIFTS) {
                List<Object> b = List.of(x, BigInteger.valueOf(c));
                BigInteger shifted = c >= 0 ? x.shiftLeft(c) : x.shiftRight(-c);
                shift.put(b, ok && Math.abs(c) <= 63 ? fx(shifted) : "error");
                left.put(b, ok && c >= 0 && c <= 63 ? fx(shifted) : "error");
                right.put(b, ok && c >= 0 && c <= 63 ? fx(x.shiftRight(c)) : "error");
            }
            for (int k : FX_INDEXES) {
                boolean index = ok && k >= 0 && k <= 63;
                set.put(List.of(BigInteger.valueOf(k), x), index ? bool(x.testBit(k)) : "error");
                copy.put(List.of(BigInteger.valueOf(k), x, true), index ? fx(x.setBit(k)) : "error");
                copy.put(List.of(BigInteger.valueOf(k), x, false), index ? fx(x.clearBit(k)) : "error");
            }
            for (int s : FX_STARTS) {
                for (int w : FX_WIDTHS) {
                    List<Object> f = List.of(x, BigInteger.valueOf(s), BigInteger.valueOf(s + w));
                    field.put(f, ok ? fx(x.shiftRight(s).and(mask(w))) : "error");
                    rev.put(f, ok ? fx(reverse(x, s, s + w)) : "error");
                    for (int c : FX_COUNTS) {
                        rot.put(List.of(x, BigInteger.valueOf(c), BigInteger.valueOf(s), BigInteger.valueOf(s + w)), ok ? fx(rotate(x, c, s, s + w)) : "error");
                    }
                }
                // The end before the start.
                field.put(List.of(x, BigInteger.valueOf(s + 1), BigInteger.valueOf(s)), "error");
                rev.put(List.of(x, BigInteger.valueOf(s + 1), BigInteger.valueOf(s)), "error");
                rot.put(List.of(x, BigInteger.ONE, BigInteger.valueOf(s + 1), BigInteger.valueOf(s)), "error");
            }
            field.put(List.of(x, BigInteger.valueOf(-1), BigInteger.ONE), "error");
        }
        List<BigInteger> some = List.of(BigInteger.ONE, BigInteger.valueOf(-1), BigInteger.valueOf(3), BigInteger.valueOf(-7), pow2(32),
                        BigInteger.valueOf(3037000500L), new BigInteger("-5555555555555555", 16), pow2(62), LONG_MAX.subtract(BigInteger.ONE), LONG_MAX, LONG_MIN,
                        LONG_MIN.add(BigInteger.ONE));
        for (BigInteger i : some) {
            for (BigInteger j : some) {
                for (BigInteger k : some) {
                    List<Object> c = List.of(i, j, k);
                    ifs.put(c, i.and(j).or(i.not().and(k)).toString());
                    addCarry.put(c, carry(i.add(j).add(k)));
                    subCarry.put(c, carry(i.subtract(j).subtract(k)));
                    mulCarry.put(c, carry(i.multiply(j).add(k)));
                }
            }
        }
        return t.done();
    }

    /** Exact integers: fixnums at the range's ends, just past them, and bignums of both signs. */
    private static final List<BigInteger> DIVIDENDS = List.of(BigInteger.ZERO, BigInteger.ONE, BigInteger.valueOf(-1), BigInteger.TWO, BigInteger.valueOf(-2),
                    BigInteger.valueOf(3), BigInteger.valueOf(-3), BigInteger.valueOf(7), BigInteger.valueOf(-7), BigInteger.valueOf(10), BigInteger.valueOf(-10),
                    BigInteger.valueOf(Long.MAX_VALUE), LONG_MIN, LONG_MIN.add(BigInteger.ONE), pow2(63), LONG_MIN.subtract(BigInteger.ONE), pow2(64), pow2(64).negate(),
                    pow2(100).add(BigInteger.valueOf(7)), pow2(100).add(BigInteger.valueOf(7)).negate(), BigInteger.valueOf(3).pow(50),
                    BigInteger.valueOf(3).pow(50).negate());

    /** The quotient of n by d, rounded as the operator says (SRFI 141), from the floor's. */
    private static BigInteger quotient(String op, BigInteger n, BigInteger d) {
        BigInteger[] qr = n.divideAndRemainder(d);
        BigInteger floor = qr[1].signum() != 0 && qr[1].signum() != d.signum() ? qr[0].subtract(BigInteger.ONE) : qr[0];
        BigInteger r = n.subtract(d.multiply(floor));
        BigInteger exact = r.signum() == 0 ? floor : null;
        // r has d's sign, |r| < |d|: n/d lies between floor and floor + 1, r/d past floor.
        int half = r.abs().shiftLeft(1).compareTo(d.abs());
        return switch (op) {
            case "floor" -> floor;
            case "ceiling" -> exact != null ? floor : floor.add(BigInteger.ONE);
            case "truncate" -> qr[0];
            case "round" -> exact != null || half < 0 || half == 0 && !floor.testBit(0) ? floor : floor.add(BigInteger.ONE);
            case "euclidean" -> d.signum() > 0 || exact != null ? floor : floor.add(BigInteger.ONE);
            // -|d|/2 <= r < |d|/2: for d > 0, r < d/2 keeps the floor; for d < 0, r >= d/2 does.
            case "balanced" -> (d.signum() > 0 ? half < 0 : r.signum() == 0 || half <= 0) ? floor : floor.add(BigInteger.ONE);
            default -> throw new IllegalArgumentException(op);
        };
    }

    private static final List<String> OPERATORS = List.of("floor", "ceiling", "truncate", "round", "euclidean", "balanced");

    /** Inexact integers, and exact ones among them: results whose doubles Java and Scheme write alike. */
    private static final List<Object> INEXACT = List.of(0.0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0, 7.0, -7.0, 10.0, -10.0, 13.0, -13.0, BigInteger.valueOf(7),
                    BigInteger.valueOf(-7), BigInteger.TWO, BigInteger.valueOf(-3));

    private static double flo(Object x) {
        return x instanceof Double d ? d : ((BigInteger) x).doubleValue();
    }

    /** The quotient of inexact x by y, as chibi's (scheme division) and our floor/ compute it. */
    private static double quotient(String op, double x, double y) {
        double e = y > 0 ? Math.floor(x / y) : Math.ceil(x / y);
        return switch (op) {
            case "floor" -> Math.floor(x / y);
            case "ceiling" -> Math.ceil(x / y);
            case "truncate" -> x / y < 0 ? Math.ceil(x / y) : Math.floor(x / y);
            case "round" -> Math.rint(x / y);
            case "euclidean" -> e;
            case "balanced" -> x - y * e >= Math.abs(y / 2) ? (y > 0 ? e + 1 : e - 1) : e;
            default -> throw new IllegalArgumentException(op);
        };
    }

    /** SRFI 141's families (and R7RS's two it re-exports) of exact and inexact integers. */
    private static List<Written> divisionCalls() {
        Table t = new Table();
        for (String op : OPERATORS) {
            Map<List<Object>, String> both = t.add(op + "/", values("(" + op + "/ (car a) (cadr a))"));
            Map<List<Object>, String> quotient = t.add(op + "-quotient", binary(op + "-quotient"));
            Map<List<Object>, String> remainder = t.add(op + "-remainder", binary(op + "-remainder"));
            for (BigInteger n : DIVIDENDS) {
                for (BigInteger d : DIVIDENDS) {
                    List<Object> a = List.of(n, d);
                    if (d.signum() == 0) {
                        both.put(a, "error");
                        quotient.put(a, "error");
                        remainder.put(a, "error");
                        continue;
                    }
                    BigInteger q = quotient(op, n, d);
                    BigInteger r = n.subtract(d.multiply(q));
                    both.put(a, "(" + q + " " + r + ")");
                    quotient.put(a, q.toString());
                    remainder.put(a, r.toString());
                }
            }
            for (Object n : INEXACT) {
                for (Object d : INEXACT) {
                    if (n instanceof BigInteger && d instanceof BigInteger) {
                        continue;
                    }
                    List<Object> a = List.of(n, d);
                    double x = flo(n);
                    double y = flo(d);
                    if (y == 0) {
                        both.put(a, "error");
                        quotient.put(a, "error");
                        remainder.put(a, "error");
                        continue;
                    }
                    double q = quotient(op, x, y);
                    double r = x - y * q;
                    both.put(a, "(" + q + " " + r + ")");
                    quotient.put(a, Double.toString(q));
                    remainder.put(a, Double.toString(r));
                }
            }
            // No integers: an error (SRFI 141).
            for (List<Object> a : List.<List<Object>> of(List.of(1.5, 2.0), List.of(BigInteger.valueOf(7), 0.5), List.of(Double.POSITIVE_INFINITY, 2.0))) {
                both.put(a, "error");
                quotient.put(a, "error");
                remainder.put(a, "error");
            }
        }
        return t.done();
    }

    /** An argument as a literal: a boolean, a double (+inf.0 as Scheme writes it) or an integer. */
    private static String literal(Object x) {
        if (x instanceof Double d) {
            return d.isInfinite() ? (d > 0 ? "+inf.0" : "-inf.0") : d.toString();
        }
        return datum(x);
    }

    /**
     * Each procedure is called at a call site of its own, in a loop over its calls, so the compiled
     * code runs its fixnum specialization, its fallback and its errors; each result is written, and
     * each error is its message, which must name the procedure.
     */
    private static void agrees(Context.Builder builder, String library, List<Written> calls) {
        StringBuilder program = new StringBuilder("(import (scheme base) (scheme cxr) (scheme write) " + library + ")\n" + """
                        (define (written x) (let ((p (open-output-string))) (write x p) (get-output-string p)))
                        (define (run f args)
                          (let loop ((args args) (acc '()))
                            (if (null? args)
                                (list->vector (reverse acc))
                                (loop (cdr args)
                                      (cons (guard (e ((error-object? e) (string-append "error: " (error-object-message e))))
                                              (written (f (car args))))
                                            acc)))))
                        (vector
                        """);
        for (Written c : calls) {
            program.append(" (run ").append(c.procedure()).append(" '(");
            for (List<Object> arguments : c.arguments()) {
                program.append('(');
                for (Object a : arguments) {
                    program.append(literal(a)).append(' ');
                }
                program.append(')');
            }
            program.append("))\n");
        }
        program.append(")\n");
        List<String> failures = new ArrayList<>();
        int count = 0;
        try (Context context = builder.out(new ByteArrayOutputStream()).build()) {
            Value results = context.eval(SCHEME, program.toString());
            for (int p = 0; p < calls.size(); p++) {
                Written c = calls.get(p);
                Value got = results.getArrayElement(p);
                for (int i = 0; i < c.arguments().size(); i++) {
                    String expected = c.expected().get(i);
                    String r = got.getArrayElement(i).asString();
                    boolean ok = expected.equals("error") ? r.startsWith("error: " + c.who() + ": ") : r.equals(expected);
                    if (!ok) {
                        failures.add("(" + c.who() + " " + c.arguments().get(i) + "): " + r + ", not " + expected);
                    }
                    count++;
                }
            }
        }
        assertTrue(failures.size() + " failures of " + count + ":\n" + String.join("\n", failures.subList(0, Math.min(50, failures.size()))), failures.isEmpty());
    }

    private static Context.Builder compiled() {
        Context.Builder builder = Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option(
                        "engine.BackgroundCompilation", "false");
        try {
            builder.build().close();
        } catch (IllegalArgumentException e) {
            Assume.assumeNoException("no optimizing Truffle runtime", e);
        }
        return builder;
    }

    private static Context.Builder interpreted() {
        return Context.newBuilder(SCHEME).allowExperimentalOptions(true).option("engine.Compilation", "false");
    }

    /**
     * Each of SRFI 143's procedures at the fixnum range's ends agrees with BigInteger, and raises an
     * error where the fixnum rule makes it one: an argument that is no fixnum, a result past the
     * range, a shift count or a bit index past 63.
     */
    @Test
    public void fixnumsAgreeWithBigIntegerInterpreted() {
        agrees(interpreted(), "(srfi 143)", fixnumCalls());
    }

    @Test
    public void fixnumsAgreeWithBigIntegerCompiled() {
        agrees(compiled(), "(srfi 143)", fixnumCalls());
    }

    /**
     * Each of SRFI 141's families, and R7RS's floor and truncate ones, agrees with BigInteger on exact
     * integers, fixnums and bignums, and with chibi-scheme's arithmetic on inexact integers; and an
     * argument that is no integer, or a zero divisor, is an error.
     */
    @Test
    public void divisionAgreesWithBigIntegerInterpreted() {
        agrees(interpreted(), "(srfi 141)", divisionCalls());
    }

    @Test
    public void divisionAgreesWithBigIntegerCompiled() {
        agrees(compiled(), "(srfi 141)", divisionCalls());
    }
}
