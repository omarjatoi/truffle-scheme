package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.junit.Test;

/**
 * M15-21: the comparators and hash tables group's libraries (AGENTS.md "Areas", HASH), SRFI 128
 * with 162, and 228, by their names (design.md D21, "Library names"), and SRFI 128's hash
 * functions, Java primitives (SrfiHashPrimitives): each agrees with the equality it goes with
 * ({@code equal?}, the default comparator's {@code =} on numbers, {@code string-ci=?}, ...) on
 * every type of value, and {@code default-hash} ends on circular and deep structure, which its walk
 * keeps on a stack of its own (AGENTS.md rule 4). What the libraries do otherwise is tested by
 * their tests (tests/srfi/128, 162 and 228, tests/srfi-ours/228), which the SRFI targets run.
 */
public class SrfiHashTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 128, Comparators (reduced): its mnemonic name, 162's too, has no bare alias. */
    private static final List<String> SRFI_128 = List.of("(srfi 128)", "(srfi 128 comparators)", "(srfi :128)", "(srfi :128 comparators)", "(srfi srfi-128)",
                    "(srfi comparators-128)");

    /** SRFI 162, Comparators sublibrary (mnemonic: comparators, shared with 128). */
    private static final List<String> SRFI_162 = List.of("(srfi 162)", "(srfi 162 comparators)", "(srfi :162)", "(srfi :162 comparators)", "(srfi srfi-162)",
                    "(srfi comparators-162)");

    /** SRFI 228, Composing Comparators (mnemonic: composing-comparators). */
    private static final List<String> SRFI_228 = List.of("(srfi 228)", "(srfi 228 composing-comparators)", "(srfi :228)", "(srfi :228 composing-comparators)",
                    "(srfi srfi-228)", "(srfi composing-comparators-228)", "(srfi composing-comparators)");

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
    public void srfi128ByEveryName() {
        assertEquals(allTrue(SRFI_128.size()), run(imports(SRFI_128, "default-hash")));
    }

    /** (srfi 162)'s names are (srfi 128)'s, as 162 asks that 128 export them. */
    @Test
    public void srfi162ByEveryName() {
        assertEquals(allTrue(SRFI_162.size()), run(imports(SRFI_162, "default-comparator")));
        assertEquals("#t", run("(import (scheme base) (scheme write) (prefix (srfi 128) a:) (prefix (srfi 162) b:))" +
                        "(display (and (eq? a:default-comparator b:default-comparator) (eq? a:pair-comparator b:pair-comparator)))"));
    }

    @Test
    public void srfi228ByEveryName() {
        assertEquals(allTrue(SRFI_228.size()), run(imports(SRFI_228, "make-product-comparator")));
    }

    /** The program's lines, each value a pair of which it prints those that hash apart. */
    private static final String HASHES = """
                    (import (scheme base) (scheme char) (scheme inexact) (scheme complex) (scheme write) (srfi 128))
                    (define-record-type point (make-point x y) point? (x point-x) (y point-y))
                    (define r (make-point 1 2))
                    (define (apart name hash same? pairs)
                      (for-each (lambda (p)
                                  (let ((a (car p)) (b (cadr p)))
                                    (cond ((not (same? a b)) (write (list name 'not-same a b)) (newline))
                                          ((not (= (hash a) (hash b))) (write (list name a b)) (newline))
                                          ((not (and (exact-integer? (hash a)) (<= 0 (hash a)) (< (hash a) (hash-bound))))
                                           (write (list name 'out-of-bounds a)) (newline)))))
                                pairs))
                    (define (objects . xs) (let ((v (list->vector (cons 'x xs)))) (vector-copy v 1)))
                    (define equal-pairs
                      (list
                       ;; numbers of each kind and exactness, = and equal?
                       (list 12 (+ 6 6)) (list (expt 10 30) (* (expt 10 15) (expt 10 15))) (list (- (expt 2 64)) (* -1 (expt 2 64)))
                       (list 1/3 (/ 2 6)) (list 1.5 (/ 3. 2)) (list -0.25 (- 0.25)) (list 1e300 (string->number "1e300"))
                       (list 5e-324 (/ 1e-323 2)) (list +inf.0 (/ 1. 0.)) (list -inf.0 (/ -1. 0.)) (list +nan.0 (- +inf.0 +inf.0))
                       (list (make-rectangular 1 2) (+ 1 (* 2 (sqrt -1)))) (list (make-rectangular 1.5 -2.5) (make-rectangular (/ 3. 2) (- (/ 5. 2))))
                       ;; characters, strings, symbols
                       (list #\\a (integer->char 97)) (list #\\x3bb (integer->char #x3bb)) (list #\\x1F600 (integer->char #x1F600))
                       (list "abc" (string #\\a #\\b #\\c)) (list "λx" (string #\\x3bb #\\x)) (list "" (make-string 0)) (list "a\\x1F600;" (string #\\a #\\x1F600))
                       (list 'abc (string->symbol "abc")) (list '|a b| (string->symbol "a b"))
                       ;; pairs, vectors, bytevectors, records, the rest
                       (list '() (list)) (list #t (not #f)) (list #f (not #t))
                       (list '(1 "a" #\\b (c . 2.5)) (list 1 (string #\\a) #\\b (cons 'c 2.5)))
                       (list (vector 1 2 3) (objects 1 2 3)) (list (vector 1.5 2.5) (objects 1.5 2.5)) (list (vector 1 2.5) (objects 1 2.5))
                       (list (vector) (make-vector 0)) (list (vector (vector 1) '(2)) (vector (objects 1) (list 2)))
                       (list (bytevector 1 2 255) (bytevector-append (bytevector 1) (bytevector 2 255)))
                       (list r r) (list (list r) (list r)) (list car car) (list (eof-object) (eof-object))))
                    (define (circular . xs) (let ((l (list-copy xs))) (set-cdr! (list-tail l (- (length l) 1)) l) l))
                    (define v1 (vector 1 #f)) (vector-set! v1 1 v1)
                    (define v2 (vector 1 (vector 1 #f))) (vector-set! (vector-ref v2 1) 1 v2)
                    (define (nest n) (let loop ((i 0) (x '())) (if (= i n) x (loop (+ i 1) (list x)))))
                    (define (iota n) (let loop ((i n) (l '())) (if (= i 0) l (loop (- i 1) (cons i l)))))
                    (define shared (let loop ((i 0) (x '(1))) (if (= i 100) x (loop (+ i 1) (cons x x)))))
                    (define structures
                      (list (list (circular 1 2) (circular 1 2 1 2)) (list (circular 'a) (cons 'a (circular 'a)))
                            (list v1 v2) (list (nest 1000000) (nest 1000000)) (list (iota 1000000) (iota 1000000))
                            (list shared (let loop ((i 0) (x '(1))) (if (= i 100) x (loop (+ i 1) (cons x x)))))))
                    """;

    /** {@code default-hash} gives {@code equal?} values one hash, numbers {@code =} ones too. */
    @Test
    public void defaultHashAgreesWithEqual() {
        assertEquals("done\n", run(HASHES + """
                        (apart 'default-hash default-hash equal? equal-pairs)
                        (apart 'default-hash default-hash equal? structures)
                        (apart 'default-hash default-hash (lambda (a b) (=? (make-default-comparator) a b))
                               (list (list 1 1.0) (list 1/2 0.5) (list 0 -0.0) (list (expt 2 70) (inexact (expt 2 70)))
                                     (list 1/1024 0.0009765625) (list (exact 5e-324) 5e-324) (list (exact 1e300) 1e300)
                                     (list 1 (make-rectangular 1.0 0.0)) (list (make-rectangular 1 2) (make-rectangular 1.0 2.0))
                                     (list (list 1 2) (list 1.0 2.0)) (list (vector 1/2) (vector 0.5)) (list r (make-point 3 4))))
                        (display "done") (newline)
                        """));
    }

    /** Each type's hash function gives its type's equal values one hash, and default-hash's. */
    @Test
    public void typedHashesAgreeWithTheirEqualities() {
        assertEquals("done\n", run(HASHES + """
                        (apart 'number-hash number-hash = (list (list 1 1.0) (list 1/2 0.5) (list 1e300 (exact 1e300)) (list 1 (make-rectangular 1.0 -0.0))))
                        (apart 'char-hash char-hash char=? (list (list #\\a (integer->char 97))))
                        (apart 'char-ci-hash char-ci-hash char-ci=? (list (list #\\a #\\A) (list #\\x17F #\\s) (list #\\x3c3 #\\x3a3) (list #\\x13a0 #\\xab70)))
                        (apart 'string-hash string-hash string=? (list (list "abc" (string #\\a #\\b #\\c))))
                        (apart 'string-ci-hash string-ci-hash string-ci=? (list (list "Straße" "STRASSE") (list "ΑΣ" "ασ") (list "abc" "ABC")))
                        (apart 'symbol-hash symbol-hash eq? (list (list 'abc (string->symbol "abc"))))
                        (apart 'boolean-hash boolean-hash eq? (list (list #t #t) (list #f #f)))
                        (apart 'char-ci-comparator (comparator-hash-function char-ci-comparator) char-ci=? (list (list #\\x17F #\\s)))
                        (apart 'string-ci-comparator (comparator-hash-function string-ci-comparator) string-ci=? (list (list "Straße" "strasse")))
                        (write (list (= (default-hash 1.5) (number-hash 1.5)) (= (default-hash #\\a) (char-hash #\\a))
                                     (= (default-hash "a") (string-hash "a")) (= (default-hash 'a) (symbol-hash 'a))
                                     (= (default-hash #t) (boolean-hash #t)) (= (string-hash "abc") (symbol-hash 'abc))
                                     (= (string-ci-hash "ABC") (string-hash "abc"))))
                        (newline)
                        (display "done") (newline)
                        """).replace("(#t #t #t #t #t #t #t)\n", ""));
    }

    /** Not all one hash: values that differ mostly hash apart. */
    @Test
    public void hashesSpread() {
        assertEquals("#t\n", run("""
                        (import (scheme base) (scheme write) (srfi 128))
                        (define (distinct hashes)
                          (let loop ((hs hashes) (seen '()))
                            (cond ((null? hs) (length seen))
                                  ((memv (car hs) seen) (loop (cdr hs) seen))
                                  (else (loop (cdr hs) (cons (car hs) seen))))))
                        (define (range n) (let loop ((i n) (l '())) (if (= i 0) l (loop (- i 1) (cons i l)))))
                        (write (and (= 1000 (distinct (map default-hash (range 1000))))
                                    (= 1000 (distinct (map (lambda (i) (default-hash (number->string i))) (range 1000))))
                                    (= 1000 (distinct (map (lambda (i) (default-hash (list i (* i i)))) (range 1000))))
                                    (= 1000 (distinct (map (lambda (i) (default-hash (/ i 1001))) (range 1000))))
                                    (= 1000 (distinct (map (lambda (i) (number-hash (+ 0.5 i))) (range 1000))))
                                    (not (= (default-hash '(1 2)) (default-hash '(2 1))))
                                    (not (= (default-hash '(1 2)) (default-hash (vector 1 2))))
                                    (not (= (default-hash (vector 1 2)) (default-hash (bytevector 1 2))))
                                    (not (= (default-hash 1) (default-hash #\\x1)))))
                        (newline)
                        """));
    }

    /** An optional bound, as SRFI 69's hash functions take: the hash's remainder. */
    @Test
    public void bounds() {
        assertEquals("(#t #t #t #t #t 0 2147483648 16064047)\n", run("""
                        (import (scheme base) (scheme write) (srfi 128))
                        (write (list (< (string-hash "abc" 7) 7) (= (string-hash "abc" 7) (modulo (string-hash "abc") 7))
                                     (< (default-hash '(1 2) 3) 3) (= (default-hash '(1) (expt 10 30)) (default-hash '(1)))
                                     (= (default-hash 'x #f) (default-hash 'x)) (number-hash 5 1) (hash-bound) (hash-salt)))
                        (newline)
                        """));
    }

    /** Errors name the procedure as the library exports it and the argument (design.md D8). */
    @Test
    public void errors() {
        assertEquals("""
                        "string-hash: argument 1 is not a string"
                        "string-ci-hash: argument 1 is not a string"
                        "char-hash: argument 1 is not a character"
                        "char-ci-hash: argument 1 is not a character"
                        "symbol-hash: argument 1 is not a symbol"
                        "number-hash: argument 1 is not a number"
                        "boolean-hash: argument 1 is not a boolean"
                        "string-hash: argument 2 is not a positive exact integer"
                        "default-hash: argument 2 is not a positive exact integer"
                        "hashing not supported"
                        """, run("""
                        (import (scheme base) (scheme write) (srfi 128))
                        (define-syntax message
                          (syntax-rules ()
                            ((_ e) (begin (write (guard (x ((error-object? x) (error-object-message x))) e 'no-error)) (newline)))))
                        (message (string-hash 'a))
                        (message (string-ci-hash 1))
                        (message (char-hash "a"))
                        (message (char-ci-hash 1))
                        (message (symbol-hash "a"))
                        (message (number-hash "1"))
                        (message (boolean-hash 0))
                        (message (string-hash "a" 0))
                        (message (default-hash "a" -1))
                        (message (comparator-hash (make-comparator number? = < #f) 1))
                        """));
    }

    /**
     * A comparator registered with the default comparators hashes its type's values in
     * default-hash's walk, so values it calls the same hash the same inside structures too.
     */
    @Test
    public void registeredComparators() {
        assertEquals("(#t #t #t #t #t)\n", run("""
                        (import (scheme base) (scheme write) (srfi 128))
                        (define-record-type point (make-point x y) point? (x point-x) (y point-y))
                        (define before (default-hash (list (make-point 1 2))))
                        (comparator-register-default!
                         (make-comparator point?
                                          (lambda (a b) (and (= (point-x a) (point-x b)) (= (point-y a) (point-y b))))
                                          (lambda (a b) (< (point-x a) (point-x b)))
                                          (lambda (p) (+ 7 (number-hash (point-x p))))))
                        (define (circular . xs) (let ((l (list-copy xs))) (set-cdr! (list-tail l (- (length l) 1)) l) l))
                        (write (list (= (default-hash (make-point 1 2)) (+ 7 (number-hash 1)))
                                     (= (default-hash (list 'a (make-point 1 2) (vector (make-point 3 4))))
                                        (default-hash (list 'a (make-point 1 9) (vector (make-point 3 0)))))
                                     (not (= (default-hash (list (make-point 1 2))) (default-hash (list (make-point 2 2)))))
                                     (= (default-hash (circular (make-point 1 2))) (default-hash (circular (make-point 1 5) (make-point 1 6))))
                                     (=? (make-default-comparator) (list (make-point 1 2)) (list (make-point 1 2)))))
                        (newline)
                        """));
    }
}
