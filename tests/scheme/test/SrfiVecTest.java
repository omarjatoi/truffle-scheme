package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.graalvm.polyglot.Value;
import org.junit.Test;

/**
 * M15-37: the vectors group's homogeneous numeric vectors (AGENTS.md "Areas", VEC), SRFI 160 and
 * SRFI 4, by their names (design.md D21, "Library names"), and the group's Java primitives
 * (SrfiVecPrimitives): each type's constructors, accessors, conversions and bulk copies, over the
 * runtime's {@code SNumericVector} (design.md D21, "Homogeneous numeric vectors"), and their
 * printed form, {@code equal?}, hash and interop. What the libraries do is tested by their tests
 * (tests/srfi/160, tests/srfi-ours/160, tests/srfi-ours/4), which the SRFI targets run.
 */
public class SrfiVecTest {

    private static final String SCHEME = "scheme";

    /** Every type but u8, and an element of each (a fixnum, a flonum or a non-real number). */
    private static final List<String[]> TYPES = List.of(new String[]{"s8", "-5"}, new String[]{"u16", "5"}, new String[]{"s16", "-5"}, new String[]{"u32", "5"},
                    new String[]{"s32", "-5"}, new String[]{"u64", "5"}, new String[]{"s64", "-5"}, new String[]{"f32", "1.5"}, new String[]{"f64", "1.5"},
                    new String[]{"c64", "1.5+0.5i"}, new String[]{"c128", "1.5+0.5i"});

    /** Every form that names SRFI 4, Homogeneous numeric vector datatypes (mnemonic: numeric-vectors). */
    private static final List<String> SRFI_4 = List.of("(srfi 4)", "(srfi 4 numeric-vectors)", "(srfi :4)", "(srfi :4 numeric-vectors)", "(srfi srfi-4)",
                    "(srfi numeric-vectors-4)", "(srfi numeric-vectors)");

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    /** The import of (scheme base), (scheme write) and every type's library. */
    private static String imports() {
        StringBuilder sb = new StringBuilder("(import (scheme base) (scheme write) (srfi 160 base) (srfi 160 u8)");
        for (String[] t : TYPES) {
            sb.append(" (srfi 160 ").append(t[0]).append(')');
        }
        return sb.append(")\n").toString();
    }

    /** What {@code expr} writes, with every type's library imported. */
    private static String write(String expr) {
        return run(imports() + "(write " + expr + ")");
    }

    /** The message of the error {@code expr} raises, with every type's library imported. */
    private static String error(String expr) {
        try (Context context = Context.newBuilder(SCHEME).out(new ByteArrayOutputStream()).err(new ByteArrayOutputStream()).build()) {
            PolyglotException e = assertThrows(PolyglotException.class, () -> context.eval(SCHEME, imports() + expr));
            assertTrue(e.getMessage(), e.isGuestException());
            return e.getMessage();
        }
    }

    // Names

    /** SRFI 4's every name is one library, whose bindings are (srfi 160 base)'s. */
    @Test
    public void srfi4ByEveryNameIs160sBase() {
        for (String name : SRFI_4) {
            assertEquals(name, "#t", run("(import (scheme base) (scheme write) (prefix (srfi 160 base) b:) (prefix " + name + " a:)) " +
                            "(write (and (eq? a:s16vector-ref b:s16vector-ref) (eq? a:list->f64vector b:list->f64vector) (eq? a:u8vector-ref bytevector-u8-ref)))"));
        }
    }

    /** A type's library and (srfi 160 base) export one binding of each name both have; u8's are R7RS's. */
    @Test
    public void sublibrariesShareBasesBindings() {
        assertEquals("#t", run("(import (scheme base) (scheme write) (prefix (srfi 160 base) b:) (srfi 160 s16) (srfi 160 u8)) " +
                        "(write (and (eq? s16vector-ref b:s16vector-ref) (eq? s16? b:s16?) (eq? u8vector-ref bytevector-u8-ref) " +
                        "(eq? u8vector-copy! bytevector-copy!) (eq? make-u8vector make-bytevector) (eq? u8? b:u8?)))"));
    }

    // The printed form and equal? on each type (plan.md M15-37, "Done when")

    @Test
    public void writeGivesSrfi160sExternalRepresentation() {
        assertEquals("#s8(-128 0 127)", write("(s8vector -128 0 127)"));
        assertEquals("#u16(0 65535)", write("(u16vector 0 65535)"));
        assertEquals("#s16(-32768 32767)", write("(s16vector -32768 32767)"));
        assertEquals("#u32(4294967295)", write("(u32vector 4294967295)"));
        assertEquals("#s32(-2147483648)", write("(s32vector -2147483648)"));
        assertEquals("#u64(18446744073709551615 9223372036854775808 0)", write("(u64vector 18446744073709551615 9223372036854775808 0)"));
        assertEquals("#s64(-9223372036854775808)", write("(s64vector -9223372036854775808)"));
        assertEquals("#f32(0.10000000149011612 +inf.0 -0.0 +nan.0)", write("(f32vector 0.1 1e40 -0.0 +nan.0)"));
        assertEquals("#f64(0.1 1.0e+300)", write("(f64vector 0.1 1e300)"));
        assertEquals("#c64(1.0+0.0i 0.10000000149011612-2.0i)", write("(c64vector 1.0 0.1-2.0i)"));
        assertEquals("#c128(1.0+0.0i 0.1-2.0i)", write("(c128vector 1.0 0.1-2.0i)"));
        assertEquals("#u8(1 255)", write("(u8vector 1 255)"));
        for (String[] t : TYPES) {
            assertEquals(t[0], "#" + t[0] + "()", write("(" + t[0] + "vector)"));
        }
    }

    @Test
    public void displayIsWrite() {
        assertEquals("#s16(1 2)#c64(1.5+0.5i)", run(imports() + "(display (s16vector 1 2)) (display (c64vector 1.5+0.5i))"));
    }

    @Test
    public void equalComparesTypeAndElements() {
        for (String[] t : TYPES) {
            String v = "(" + t[0] + "vector " + t[1] + " " + t[1] + ")";
            assertEquals(t[0], "(#t #f #f #f #t #f)", write("(let ((v " + v + ")) (list (equal? v " + v + ") (equal? v (" + t[0] + "vector " + t[1] + ")) (eqv? v " + v + ") (eq? v " + v +
                            ") (eqv? v v) (equal? v (vector " + t[1] + " " + t[1] + "))))"));
        }
        // Distinct types, the same numbers.
        assertEquals("(#f #f #f #t)", write("(list (equal? (s16vector 1) (u16vector 1)) (equal? (s32vector 1) (u32vector 1)) (equal? (s8vector 1) (u8vector 1)) " +
                        "(equal? (u8vector 1) (bytevector 1)))"));
        // Elements as eqv? compares them: flonums by their bits.
        assertEquals("(#t #f #t #f)", write("(list (equal? (f64vector +nan.0) (f64vector +nan.0)) (equal? (f64vector 0.0) (f64vector -0.0)) " +
                        "(equal? (f32vector +nan.0) (f32vector +nan.0)) (equal? (c64vector 0.0) (c64vector -0.0)))"));
        // Inside other structure, and a long one.
        assertEquals("#t", write("(equal? (list (vector (s16vector 1 2)) (f32vector 1.5)) (list (vector (s16vector 1 2)) (f32vector 1.5)))"));
        assertEquals("(#t #f)", write("(let ((a (make-u64vector 100000 18446744073709551615)) (b (make-u64vector 100000 18446744073709551615))) " +
                        "(let ((r (equal? a b))) (u64vector-set! b 99999 0) (list r (equal? a b))))"));
    }

    /** equal?'s hash (SRFI 128's default-hash) follows equal?: by type and elements, not identity. */
    @Test
    public void defaultHashFollowsEqual() {
        assertEquals("(#t #t)", run(imports().replace(")\n", " (srfi 128))\n") + "(write (list (= (default-hash (s16vector 1 2)) (default-hash (s16vector 1 2))) " +
                        "(= (default-hash (list (c64vector 1.5+0.5i))) (default-hash (list (c64vector 1.5+0.5i))))))"));
    }

    // Each primitive, on each type

    @Test
    public void makeFillsWithZerosOrTheFill() {
        for (String[] t : TYPES) {
            String zero = t[1].contains("i") ? "0.0+0.0i" : t[1].contains(".") ? "0.0" : "0";
            assertEquals(t[0], "(" + zero + " " + zero + " " + t[1] + " " + t[1] + " 0)", write("(append (" + t[0] + "vector->list (make-" + t[0] + "vector 2)) (" + t[0] + "vector->list (make-" +
                            t[0] + "vector 2 " + t[1] + ")) (list (" + t[0] + "vector-length (make-" + t[0] + "vector 0))))"));
        }
    }

    @Test
    public void constructorPredicateLengthRefSet() {
        for (String[] t : TYPES) {
            String p = t[0];
            assertEquals(p, "(#t #f #f #f 3 " + t[1] + " " + t[1] + " #t)", write("(let ((v (" + p + "vector " + t[1] + " " + t[1] + " " + t[1] + "))) " + "(" + p + "vector-set! v 1 " + t[1] +
                            ") (list (" + p + "vector? v) (" + p + "vector? (vector)) (" + p + "vector? (bytevector)) (vector? v) (" + p + "vector-length v) (" + p + "vector-ref v 0) (" + p +
                            "vector-ref v 1) (" + p + "? " + t[1] + ")))"));
        }
    }

    @Test
    public void conversions() {
        for (String[] t : TYPES) {
            String p = t[0];
            String x = t[1];
            assertEquals(p, "((" + x + " " + x + ") (" + x + ") #(" + x + ") (" + x + " " + x + ") (" + x + ") (" + x + "))",
                            write("(let ((v (list->" + p + "vector (list " + x + " " + x + " " + x + ")))) (list (" + p + "vector->list v 1) (" + p + "vector->list v 1 2) (" + p +
                                            "vector->vector v 2) (" + p + "vector->list (vector->" + p + "vector (vector " + x + " " + x + " " + x + ") 1)) (" + p + "vector->list (" + p +
                                            "vector-copy v 2)) (" + p + "vector->list (" + p + "vector-copy v 0 1))))"));
        }
    }

    @Test
    public void copyFillAppend() {
        for (String[] t : TYPES) {
            String p = t[0];
            String x = t[1];
            String z = x.contains("i") ? "0.0+0.0i" : x.contains(".") ? "0.0" : "0";
            assertEquals(p, "((" + z + " " + x + " " + x + " " + z + ") (" + z + " " + x + " " + z + " " + z + ") (" + x + " " + z + " " + x + "))",
                            write("(let ((v (make-" + p + "vector 4)) (w (make-" + p + "vector 4))) (" + p + "vector-fill! v " + x + " 1 3) (" + p + "vector-copy! w 1 v 2 3) " + "(list (" + p +
                                            "vector->list v) (" + p + "vector->list w) (" + p + "vector->list (" + p + "vector-append (" + p + "vector " + x + ") (" + p + "vector " + z + ") (" + p +
                                            "vector " + x + ")))))"));
        }
    }

    /** copy! from a vector to itself is as if through a temporary, either way the ranges overlap. */
    @Test
    public void copyIntoItselfOverlapping() {
        assertEquals("((1 1 2 3 5) (2 3 4 4 5) (1 1 2 3 5))", write("(list (let ((v (s16vector 1 2 3 4 5))) (s16vector-copy! v 1 v 0 3) (s16vector->list v)) " +
                        "(let ((v (s16vector 1 2 3 4 5))) (s16vector-copy! v 0 v 1 4) (s16vector->list v)) " + "(let ((v (u8vector 1 2 3 4 5))) (u8vector-copy! v 1 v 0 3) (u8vector->list v)))"));
        assertEquals("(1.0+2.0i 1.0+2.0i 3.0+0.0i)", write("(let ((v (c128vector 1.0+2.0i 3.0 5.0))) (c128vector-copy! v 1 v 0 2) (c128vector->list v))"));
    }

    @Test
    public void u8vectorsAreBytevectors() {
        assertEquals("(#t #u8(1 2) (1 2) #u8(7 7) #(1 2) #u8(3 4) #t #f)", write("(let ((v (list->u8vector '(1 2)))) (list (bytevector? v) v (u8vector->list v) " +
                        "(let ((w (bytevector 0 0))) (u8vector-fill! w 7) w) (u8vector->vector v) (vector->u8vector #(3 4)) (u8? 255) (u8? 256)))"));
    }

    // Elements: the valid ones only, never converted (design.md D21)

    @Test
    public void elementsAtTheRangesEnds() {
        assertEquals("(18446744073709551615 9223372036854775808 9223372036854775807 0)", write("(u64vector->list (u64vector 18446744073709551615 " + "9223372036854775808 9223372036854775807 0))"));
        assertEquals("(4294967295 65535 255 -128 -32768 -2147483648)", write("(list (u32vector-ref (u32vector 4294967295) 0) (u16vector-ref (u16vector 65535) 0) " +
                        "(u8vector-ref (u8vector 255) 0) (s8vector-ref (s8vector -128) 0) (s16vector-ref (s16vector -32768) 0) (s32vector-ref (s32vector -2147483648) 0))"));
        assertEquals("(#t #f #f #f #t #f #t #f #t #t #f #f)", write("(list (u64? 18446744073709551615) (u64? 18446744073709551616) (u64? -1) (s64? 9223372036854775808) " +
                        "(f32? 1.5) (f32? 1) (c64? 1.0) (c64? 1+2i) (c128? 1.0+2.0i) (f64? +nan.0) (s8? 'x) (c64? \"1.0\"))"));
    }

    @Test
    public void invalidElementsAreErrors() {
        assertTrue(error("(s8vector 128)"), error("(s8vector 128)").contains("s8vector: argument 1 is not an s8 value (an exact integer from -128 to 127)"));
        assertTrue(error("(u64vector -1)").contains("u64vector: argument 1 is not a u64 value"));
        assertTrue(error("(u64vector 18446744073709551616)").contains("u64vector: argument 1 is not a u64 value"));
        assertTrue(error("(f64vector 1)").contains("f64vector: argument 1 is not an f64 value (an inexact real)"));
        assertTrue(error("(f32vector 1.0+2.0i)").contains("f32vector: argument 1 is not an f32 value"));
        assertTrue(error("(c64vector 1)").contains("c64vector: argument 1 is not a c64 value (an inexact number)"));
        assertTrue(error("(make-u16vector 2 -1)").contains("make-u16vector: argument 2 is not a u16 value"));
        assertTrue(error("(s16vector-set! (s16vector 1) 0 1.0)").contains("s16vector-set!: argument 3 is not an s16 value"));
        assertTrue(error("(list->s32vector '(1 2.0))").contains("list->s32vector: argument 1 has an element that is not an s32 value"));
        assertTrue(error("(vector->u32vector #(1 -2))").contains("vector->u32vector: argument 1 has an element that is not a u32 value"));
        assertTrue(error("(u8vector-fill! (bytevector 1) 256)").contains("u8vector-fill!: argument 2 is not a u8 value"));
        assertTrue(error("(s16vector-ref (u16vector 1) 0)").contains("s16vector-ref: argument 1 is not an s16vector"));
        assertTrue(error("(f32vector-ref (f32vector 1.5) 1)").contains("f32vector-ref: argument 2 is not an index from 0 to 0"));
        assertTrue(error("(c64vector-copy! (c64vector 1.0) 0 (c64vector 1.0 2.0))").contains("c64vector-copy!: argument 2 is not "));
        assertTrue(error("(s16vector-append (s16vector) (u16vector))").contains("s16vector-append: argument 2 is not an s16vector"));
    }

    // Rule 4: no Java recursion proportional to a structure's depth; long lists and vectors.

    @Test
    public void longListsAndVectors() {
        assertEquals("(1000000 1000000 1000000 #t)", write("(let* ((l (make-list 1000000 3)) (v (list->s32vector l))) (list (s32vector-length v) " +
                        "(length (s32vector->list v)) (vector-length (s32vector->vector v)) (equal? v (vector->s32vector (s32vector->vector v)))))"));
        assertEquals("#t", write("(let loop ((i 0) (a (c64vector 1.0)) (b (c64vector 1.0))) (if (= i 100000) (equal? a b) (loop (+ i 1) (list a) (list b))))"));
    }

    // Interop (design.md D10): an array of numbers

    @Test
    public void interopSeesAnArrayOfNumbers() {
        try (Context context = Context.newBuilder(SCHEME).build()) {
            String imports = "(import (scheme base) (srfi 160 s16) (srfi 160 u64) (srfi 160 f32))\n";
            Value v = context.eval(SCHEME, imports + "(s16vector 1 -2 3)");
            assertTrue(v.hasArrayElements());
            assertEquals(3, v.getArraySize());
            assertEquals(-2, v.getArrayElement(1).asInt());
            assertEquals("s16vector", v.getMetaObject().getMetaSimpleName());
            v.setArrayElement(0, 7);
            assertEquals(7, v.getArrayElement(0).asInt());
            assertThrows(RuntimeException.class, () -> v.setArrayElement(0, 40000));
            assertThrows(RuntimeException.class, () -> v.setArrayElement(0, 1.5));
            assertEquals(7, v.getArrayElement(0).asInt());
            assertEquals("#s16(7 -2 3)", v.toString());
            Value u = context.eval(SCHEME, imports + "(u64vector 18446744073709551615)");
            assertEquals("18446744073709551615", u.getArrayElement(0).asBigInteger().toString());
            Value f = context.eval(SCHEME, imports + "(f32vector 1.5)");
            assertEquals(1.5, f.getArrayElement(0).asDouble(), 0);
            f.setArrayElement(0, 0.25);
            assertEquals(0.25, f.getArrayElement(0).asDouble(), 0);
            assertFalse(f.getArrayElement(0).isString());
        }
    }
}
