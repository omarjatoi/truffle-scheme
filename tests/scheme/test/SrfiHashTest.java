package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.Value;
import org.junit.Test;

/**
 * M15-21 and M15-22: the comparators and hash tables group's libraries (AGENTS.md "Areas", HASH),
 * SRFI 128 with 162, and 228, by their names (design.md D21, "Library names"), and SRFI 128's hash
 * functions, Java primitives (SrfiHashPrimitives): each agrees with the equality it goes with
 * ({@code equal?}, the default comparator's {@code =} on numbers, {@code string-ci=?}, ...) on
 * every type of value, and {@code default-hash} ends on circular and deep structure, which its walk
 * keeps on a stack of its own (AGENTS.md rule 4). What the libraries do otherwise is tested by
 * their tests (tests/srfi/128, 162 and 228, tests/srfi-ours/228), which the SRFI targets run.
 *
 * <p>
 * And SRFI 125's hash tables, with SRFI 69's names (design.md D21, "Hash tables"): their names;
 * the hashes of the built-in equivalences, which agree with {@code eq?}, {@code eqv?} and
 * {@code equal?}, {@code equal?}'s ending on circular and deep keys; an {@code eq?} table's keys
 * found after collections, which move them; the value's printing and interop; and the primitives'
 * messages. tests/srfi/125, tests/srfi-ours/125 and tests/srfi/69 test the procedures, on every
 * kind of table.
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

    /** SRFI 125, Intermediate hash tables (mnemonic: hashtables). */
    private static final List<String> SRFI_125 = List.of("(srfi 125)", "(srfi 125 hashtables)", "(srfi :125)", "(srfi :125 hashtables)", "(srfi srfi-125)",
                    "(srfi hashtables-125)", "(srfi hashtables)");

    /** SRFI 69, Basic hash tables (mnemonic: basic-hash-tables). */
    private static final List<String> SRFI_69 = List.of("(srfi 69)", "(srfi 69 basic-hash-tables)", "(srfi :69)", "(srfi :69 basic-hash-tables)", "(srfi srfi-69)",
                    "(srfi basic-hash-tables-69)", "(srfi basic-hash-tables)");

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

    @Test
    public void srfi125ByEveryName() {
        assertEquals(allTrue(SRFI_125.size()), run(imports(SRFI_125, "hash-table-ref")));
    }

    /**
     * (srfi 69)'s names are (srfi 125)'s, but for make-hash-table, alist->hash-table and
     * hash-table-copy, whose SRFI 69 meanings differ, and hash, which SRFI 69 asks to be good for
     * equal?.
     */
    @Test
    public void srfi69ByEveryName() {
        assertEquals(allTrue(SRFI_69.size()), run(imports(SRFI_69, "hash-table-walk")));
        assertEquals("(#t #t #t #t #f #f #f #f)", run("""
                        (import (scheme base) (scheme write) (prefix (srfi 69) a:) (prefix (srfi 125) b:))
                        (display (list (eq? a:hash-table-ref b:hash-table-ref) (eq? a:hash-table-fold b:hash-table-fold)
                                       (eq? a:string-hash b:string-hash) (eq? a:hash-by-identity b:hash-by-identity)
                                       (eq? a:make-hash-table b:make-hash-table) (eq? a:alist->hash-table b:alist->hash-table)
                                       (eq? a:hash-table-copy b:hash-table-copy) (eq? a:hash b:hash)))
                        """));
    }

    /**
     * The built-in equivalences' hashes, as hash-table-hash-function gives them: values the
     * equivalence calls the same hash the same, of every type.
     */
    @Test
    public void builtInHashesAgreeWithTheirEquivalences() {
        assertEquals("done\n", run(HASHES.replace("(srfi 128))", "(srfi 128) (srfi 125))") + """
                        (define (hash-of equality) (hash-table-hash-function (make-hash-table equality)))
                        (define eqv-pairs
                          (list (list 12 (+ 6 6)) (list (expt 10 30) (* (expt 10 15) (expt 10 15))) (list 1/3 (/ 2 6)) (list 1.5 (/ 3. 2))
                                (list +nan.0 (- +inf.0 +inf.0)) (list -0.0 (- 0.0)) (list (make-rectangular 1 2) (+ 1 (* 2 (sqrt -1))))
                                (list #\\a (integer->char 97)) (list #t (not #f)) (list 'abc (string->symbol "abc")) (list r r) (list car car)
                                (list '() (list))))
                        (apart 'eq (hash-of eq?) eq? (list (list 12 (+ 6 6)) (list 1.5 (/ 3. 2)) (list #\\x3bb (integer->char #x3bb))
                                                            (list #f (not #t)) (list 'a (string->symbol "a")) (list r r)))
                        (apart 'hash-by-identity hash-by-identity eq? (list (list 12 (+ 6 6)) (list r r)))
                        (apart 'eqv (hash-of eqv?) eqv? eqv-pairs)
                        (apart 'equal (hash-of equal?) equal? equal-pairs)
                        (apart 'equal (hash-of equal?) equal? structures)
                        (apart 'string (hash-of string=?) string=? (list (list "abc" (string #\\a #\\b #\\c))))
                        (apart 'string-ci (hash-of string-ci=?) string-ci=? (list (list "Straße" "STRASSE") (list "ΑΣ" "ασ")))
                        (display "done") (newline)
                        """));
    }

    /**
     * equal?'s hash, unlike default-hash, tells records and procedures apart, by identity; so
     * does eq?'s; and both spread.
     */
    @Test
    public void identityHashesSpread() {
        assertEquals("(1000 1000 1000 1000)\n", run("""
                        (import (scheme base) (scheme write) (srfi 125))
                        (define-record-type point (make-point x) point? (x point-x))
                        (define (distinct hashes)
                          (let loop ((hs hashes) (seen '()))
                            (cond ((null? hs) (length seen))
                                  ((memv (car hs) seen) (loop (cdr hs) seen))
                                  (else (loop (cdr hs) (cons (car hs) seen))))))
                        (define points (let loop ((i 0) (l '())) (if (= i 1000) l (loop (+ i 1) (cons (make-point i) l)))))
                        (define equal-hash (hash-table-hash-function (make-hash-table equal?)))
                        (write (list (distinct (map equal-hash points)) (distinct (map hash-by-identity points))
                                     (distinct (map (lambda (p) (equal-hash (vector 'x p))) points))
                                     (distinct (map (lambda (p) (equal-hash (lambda () p))) points))))
                        (newline)
                        """));
    }

    /**
     * A table over equal? finds circular keys, and deep and long ones, by keys equal? calls the
     * same, as the hash's walk ends on them (AGENTS.md rule 4).
     */
    @Test
    public void equalTablesTakeCircularAndDeepKeys() {
        assertEquals("(c v n i 4)\n", run("""
                        (import (scheme base) (scheme write) (srfi 125))
                        (define (circular . xs) (let ((l (list-copy xs))) (set-cdr! (list-tail l (- (length l) 1)) l) l))
                        (define (nest n) (let loop ((i 0) (x '())) (if (= i n) x (loop (+ i 1) (list x)))))
                        (define (iota n) (let loop ((i n) (l '())) (if (= i 0) l (loop (- i 1) (cons i l)))))
                        (define v1 (vector 1 #f)) (vector-set! v1 1 v1)
                        (define v2 (vector 1 (vector 1 #f))) (vector-set! (vector-ref v2 1) 1 v2)
                        (define ht (make-hash-table equal?))
                        (hash-table-set! ht (circular 1 2) 'c v1 'v (nest 1000000) 'n (iota 1000000) 'i)
                        (write (list (hash-table-ref ht (circular 1 2 1 2)) (hash-table-ref ht v2) (hash-table-ref ht (nest 1000000))
                                     (hash-table-ref ht (iota 1000000)) (hash-table-size ht)))
                        (newline)
                        """));
    }

    /**
     * An eq? table hashes a record by its identity hash code, which a collection never changes:
     * its keys are found after collections have moved them, in tables of both kinds.
     */
    @Test
    public void eqKeysSurviveCollections() {
        try (Context context = Context.newBuilder(SCHEME).build()) {
            Value check = context.eval(SCHEME, """
                            (import (scheme base) (srfi 125))
                            (define-record-type point (make-point x) point? (x point-x))
                            (define points (let loop ((i 0) (l '())) (if (= i 2000) l (loop (+ i 1) (cons (make-point i) l)))))
                            (define tables (list (make-hash-table eq?) (make-hash-table eqv?) (make-hash-table equal?)
                                                 (make-hash-table (lambda (a b) (eq? a b)) hash-by-identity)))
                            (for-each (lambda (ht) (for-each (lambda (p) (hash-table-set! ht p (point-x p))) points)) tables)
                            (lambda ()
                              (map (lambda (ht)
                                     (let loop ((ps points) (found 0))
                                       (if (null? ps)
                                           found
                                           (loop (cdr ps) (if (eqv? (hash-table-ref/default ht (car ps) #f) (point-x (car ps)))
                                                              (+ found 1)
                                                              found)))))
                                   tables))
                            """);
            for (int i = 0; i < 3; i++) {
                byte[][] garbage = new byte[1000][];
                for (int j = 0; j < garbage.length; j++) {
                    garbage[j] = new byte[10000];
                }
                System.gc();
            }
            assertEquals("(2000 2000 2000 2000)", check.execute().toString());
        }
    }

    /** A table is a value of its own type: printed, and a meta object to interop. */
    @Test
    public void tablesAreValuesOfTheirOwn() {
        assertEquals("#<hash-table> (#t #f #f #f)\n", run("""
                        (import (scheme base) (scheme write) (srfi 125))
                        (define ht (make-hash-table eq?))
                        (write ht) (display " ")
                        (write (list (hash-table? ht) (procedure? ht) (vector? ht) (hash-table? (vector))))
                        (newline)
                        """));
        try (Context context = Context.newBuilder(SCHEME).build()) {
            Value table = context.eval(SCHEME, "(import (scheme base) (srfi 125)) (make-hash-table equal?)");
            assertEquals("hash-table", table.getMetaObject().getMetaSimpleName());
            assertEquals("#<hash-table>", table.toString());
        }
    }

    /** The primitives' errors name the procedure the library exports, and what is wrong. */
    @Test
    public void tableErrors() {
        assertEquals("""
                        "hash-table-size: argument 1 is not a hash table"
                        "hash-table-set!: the hash table is immutable"
                        "hash-table-delete!: the hash table is immutable"
                        "hash-table-clear!: the hash table is immutable"
                        "hash-table-pop!: the hash table is empty"
                        "hash table: a key of a table over string=? or string-ci=? is not a string"
                        "hash table: the hash function returned no exact integer"
                        "hash-by-identity: argument 2 is not a positive exact integer"
                        "make-hash-table: weak and ephemeral hash tables are SRFI 126's, not SRFI 125's"
                        "make-hash-table: not a comparator or an equality predicate"
                        "make-hash-table: no hash function for this equality predicate"
                        "make-hash-table: the comparator has no hash function"
                        "hash-table-ref: the key is not in the hash table"
                        "hash table: the key is not of the type of the table's comparator"
                        """, run("""
                        (import (scheme base) (scheme write) (srfi 125) (srfi 128))
                        (define-syntax message
                          (syntax-rules ()
                            ((_ e) (begin (write (guard (x ((error-object? x) (error-object-message x))) e 'no-error)) (newline)))))
                        (message (hash-table-size 'a))
                        (message (hash-table-set! (hash-table eq-comparator) 'a 1))
                        (message (hash-table-delete! (hash-table-copy (make-hash-table = abs)) 1))
                        (message (hash-table-clear! (hash-table-copy (make-hash-table eq?))))
                        (message (hash-table-pop! (make-hash-table eq?)))
                        (message (hash-table-set! (make-hash-table string=?) 'a 1))
                        (message (hash-table-set! (make-hash-table = (lambda (x) 'a)) 1 1))
                        (message (hash-by-identity 'a 0))
                        (message (make-hash-table eq? 'weak-keys))
                        (message (make-hash-table 5))
                        (message (make-hash-table =))
                        (message (make-hash-table (make-comparator number? = < #f)))
                        (message (hash-table-ref (make-hash-table eq?) 'a))
                        (message (hash-table-ref (make-hash-table (make-comparator number? = < number-hash)) 'a))
                        """));
    }
}
