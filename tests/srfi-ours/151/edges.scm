;; Tests of SRFI 151 (ours), beside its repository's chibi-test.scm: its core operations, Java
;; primitives with a fixnum specialization and BigInteger behind it (plan.md M15-31), against a
;; reference written with R7RS's arithmetic alone (floor division by powers of two reads an integer's
;; two's complement bits), on integers at the fixnum range's ends (2^63 - 1, -2^63), just past them,
;; and on bignums of both signs; shifts by 63, 64 and more, and by a bignum; the Scheme procedures
;; over the primitives at the same ends; and the errors the primitives raise.
(import (scheme base) (scheme write) (chibi test) (srfi 151))

(define max-fixnum 9223372036854775807)
(define min-fixnum -9223372036854775808)

(define numbers
  (list 0 1 -1 2 -6 255 -256 #x5555555555555555 (- #x5555555555555555)
        (- max-fixnum 1) max-fixnum min-fixnum (+ min-fixnum 1)
        (+ max-fixnum 1) (- min-fixnum 1) (- min-fixnum 2)
        (expt 2 64) (- (expt 2 64)) (- (expt 2 64) 1) (- 1 (expt 2 64))
        (- (expt 2 100) 1) (- (expt 2 100))
        12345678901234567890123456789 -98765432109876543210987654321))

;; ---- The reference: R7RS arithmetic only --------------------------------------------------------

(define (sign-word? n) (or (= n 0) (= n -1)))
(define (low-bit n) (modulo n 2))
(define (sign-bit n) (if (negative? n) 1 0))

;; The integer whose bits are (op bit-of-a bit-of-b), op of two bits, 0 or 1.
(define (reference op a b)
  (let loop ((a a) (b b) (place 1) (acc 0))
    (if (and (sign-word? a) (sign-word? b))
        (if (= 1 (op (sign-bit a) (sign-bit b))) (- acc place) acc)
        (loop (floor-quotient a 2) (floor-quotient b 2) (* place 2)
              (+ acc (* place (op (low-bit a) (low-bit b))))))))

(define (and2 x y) (* x y))
(define (ior2 x y) (max x y))
(define (xor2 x y) (modulo (+ x y) 2))
(define (not1 x) (- 1 x))

(define (ref-bit-count n)
  (let loop ((n n) (count 0))
    (if (sign-word? n)
        count
        (loop (floor-quotient n 2) (if (= (low-bit n) (sign-bit n)) count (+ count 1))))))

(define (ref-integer-length n)
  (let loop ((n n) (length 0))
    (if (sign-word? n) length (loop (floor-quotient n 2) (+ length 1)))))

(define (ref-first-set-bit n)
  (if (zero? n)
      -1
      (let loop ((n n) (i 0))
        (if (odd? n) i (loop (floor-quotient n 2) (+ i 1))))))

(define (ref-bit n i) (low-bit (floor-quotient n (expt 2 i))))

(define (ref-shift n count)
  (if (negative? count) (floor-quotient n (expt 2 (- count))) (* n (expt 2 count))))

(define (ref-bit-field n start end)
  (modulo (floor-quotient n (expt 2 start)) (expt 2 (- end start))))

;; The arguments for which (proc arg ...) isn't (ref arg ...): each of the lists' elements.
(define (mismatches proc ref . lists)
  (let loop ((combinations (let product ((lists lists))
                             (if (null? lists)
                                 '(())
                                 (let ((rest (product (cdr lists))))
                                   (apply append
                                          (map (lambda (x) (map (lambda (r) (cons x r)) rest))
                                               (car lists)))))))
             (bad '()))
    (if (null? combinations)
        (reverse bad)
        (loop (cdr combinations)
              (if (equal? (apply proc (car combinations)) (apply ref (car combinations)))
                  bad
                  (cons (car combinations) bad))))))

(define (error-message thunk)
  (guard (e ((error-object? e) (error-object-message e)))
    (thunk)
    'no-error))

(test-begin "srfi-151-edges")

(test-group "the logical operations against the reference"
  (test '() (mismatches bitwise-not (lambda (a) (- -1 a)) numbers))
  (test '() (mismatches bitwise-and (lambda (a b) (reference and2 a b)) numbers numbers))
  (test '() (mismatches bitwise-ior (lambda (a b) (reference ior2 a b)) numbers numbers))
  (test '() (mismatches bitwise-xor (lambda (a b) (reference xor2 a b)) numbers numbers))
  (test '() (mismatches bitwise-eqv (lambda (a b) (reference (lambda (x y) (not1 (xor2 x y))) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-nand (lambda (a b) (reference (lambda (x y) (not1 (and2 x y))) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-nor (lambda (a b) (reference (lambda (x y) (not1 (ior2 x y))) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-andc1 (lambda (a b) (reference (lambda (x y) (and2 (not1 x) y)) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-andc2 (lambda (a b) (reference (lambda (x y) (and2 x (not1 y))) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-orc1 (lambda (a b) (reference (lambda (x y) (ior2 (not1 x) y)) a b))
                        numbers numbers))
  (test '() (mismatches bitwise-orc2 (lambda (a b) (reference (lambda (x y) (ior2 x (not1 y))) a b))
                        numbers numbers)))

(test-group "any number of arguments"
  (test -1 (bitwise-and))
  (test 0 (bitwise-ior))
  (test 0 (bitwise-xor))
  (test -1 (bitwise-eqv))
  (test min-fixnum (bitwise-and min-fixnum))
  (test (expt 2 100) (bitwise-ior (expt 2 100)))
  (test 5 (bitwise-and (+ (expt 2 100) 5) -1 7))
  (test (+ (expt 2 100) (- (expt 2 64) 1)) (bitwise-ior (expt 2 100) (expt 2 63) max-fixnum 0))
  (test 0 (bitwise-xor (expt 2 100) 3 (expt 2 100) 3))
  (test max-fixnum (bitwise-xor min-fixnum -1))
  (test (expt 2 63) (bitwise-and (- (expt 2 64) 1) min-fixnum -1))
  (test max-fixnum (bitwise-and (- (expt 2 64) 1) max-fixnum))
  (test (bitwise-eqv 1 (bitwise-eqv 2 (expt 2 70))) (bitwise-eqv 1 2 (expt 2 70)))
  (test (bitwise-eqv (bitwise-eqv 1 2) (expt 2 70)) (bitwise-eqv 1 2 (expt 2 70))))

(test-group "bitwise-not at the ends"
  (test min-fixnum (bitwise-not max-fixnum))
  (test max-fixnum (bitwise-not min-fixnum))
  (test (- (expt 2 63)) (bitwise-not (- (expt 2 63) 1)))
  (test (expt 2 63) (bitwise-not (- -1 (expt 2 63))))
  (test (- -1 (expt 2 63)) (bitwise-not (expt 2 63))))

(test-group "arithmetic-shift against the reference"
  (test '() (mismatches arithmetic-shift ref-shift numbers
                        '(0 1 2 31 32 62 63 64 65 100 128 -1 -2 -31 -62 -63 -64 -65 -100 -200))))

(test-group "arithmetic-shift at the ends"
  (test min-fixnum (arithmetic-shift -1 63))
  (test (expt 2 63) (arithmetic-shift 1 63))
  (test (expt 2 64) (arithmetic-shift 1 64))
  (test (- (expt 2 64)) (arithmetic-shift -1 64))
  (test (- (expt 2 62)) (arithmetic-shift min-fixnum -1))
  (test -1 (arithmetic-shift min-fixnum -63))
  (test -1 (arithmetic-shift min-fixnum -64))
  (test -1 (arithmetic-shift min-fixnum -1000))
  (test 0 (arithmetic-shift max-fixnum -63))
  (test 0 (arithmetic-shift max-fixnum -64))
  (test (* 2 min-fixnum) (arithmetic-shift min-fixnum 1))
  (test (- (expt 2 64) 2) (arithmetic-shift max-fixnum 1))
  (test min-fixnum (arithmetic-shift (- (expt 2 64)) -1))
  (test max-fixnum (arithmetic-shift (- (expt 2 64) 1) -1))
  (test (expt 2 1000) (arithmetic-shift 1 1000))
  (test 1 (arithmetic-shift (expt 2 1000) -1000))
  (test 0 (arithmetic-shift (expt 2 1000) -1001))
  (test -1 (arithmetic-shift (- (expt 2 1000)) -1001))
  (test 0 (arithmetic-shift 0 (expt 2 70)))
  (test 0 (arithmetic-shift 5 (- (expt 2 70))))
  (test -1 (arithmetic-shift -5 (- (expt 2 70))))
  (test 0 (arithmetic-shift (expt 2 100) (- (expt 2 70))))
  (test -1 (arithmetic-shift (- (expt 2 100)) (- (expt 2 70)))))

(test-group "bit-count, integer-length and first-set-bit against the reference"
  (test '() (mismatches bit-count ref-bit-count numbers))
  (test '() (mismatches integer-length ref-integer-length numbers))
  (test '() (mismatches first-set-bit ref-first-set-bit numbers))
  (test '(63 63 64 64 1 1) (map bit-count (list max-fixnum min-fixnum (- (expt 2 64) 1) (- (expt 2 64))
                                                (expt 2 63) (- -1 (expt 2 63)))))
  (test '(63 63 64 65 64 64) (map integer-length (list max-fixnum min-fixnum (expt 2 63) (expt 2 64)
                                                       (- (expt 2 64)) (- -1 (expt 2 63)))))
  (test '(0 63 63 64 64 0) (map first-set-bit (list max-fixnum min-fixnum (expt 2 63) (expt 2 64)
                                                    (- (expt 2 64)) (- -1 (expt 2 63))))))

(test-group "bit-set?, copy-bit and bit-field against the reference"
  (define indexes '(0 1 30 31 62 63 64 65 99 100 101 200))
  (test '() (mismatches bit-set? (lambda (i n) (= 1 (ref-bit n i))) indexes numbers))
  (test '() (mismatches copy-bit
                        (lambda (i n b)
                          (let ((now (ref-bit n i)) (place (expt 2 i)))
                            (cond ((eq? (= now 1) b) n) (b (+ n place)) (else (- n place)))))
                        indexes numbers '(#t #f)))
  (test '() (mismatches (lambda (n s w) (bit-field n s (+ s w)))
                        (lambda (n s w) (ref-bit-field n s (+ s w)))
                        numbers '(0 1 31 62 63 64 65 100 300) '(0 1 2 62 63 64 65 101))))

(test-group "bit-set?, copy-bit and bit-field at the ends"
  (test #t (bit-set? 63 min-fixnum))
  (test #f (bit-set? 63 max-fixnum))
  (test #t (bit-set? 62 max-fixnum))
  (test #t (bit-set? (expt 2 70) -1))
  (test #f (bit-set? (expt 2 70) (expt 2 100)))
  (test #t (bit-set? (expt 2 70) (- (expt 2 100))))
  (test (expt 2 63) (copy-bit 63 0 #t))
  (test max-fixnum (copy-bit 0 (- max-fixnum 1) #t))
  (test (- (expt 2 64) 1) (copy-bit 63 max-fixnum #t))
  (test (- -1 (expt 2 63)) (copy-bit 63 -1 #f))
  (test (- (expt 2 64)) (copy-bit 63 min-fixnum #f))
  (test -1 (copy-bit 63 (- min-fixnum 1) #t))
  (test max-fixnum (copy-bit 63 (- (expt 2 64) 1) #f))
  (test -1 (copy-bit (expt 2 70) -1 #t))
  (test 5 (copy-bit (expt 2 70) 5 #f))
  (test (- (expt 2 64) 1) (bit-field -1 0 64))
  (test max-fixnum (bit-field -1 0 63))
  (test (- (expt 2 62) 1) (bit-field -1 0 62))
  (test 1 (bit-field min-fixnum 63 64))
  (test (- (expt 2 100) 1) (bit-field min-fixnum 63 163))
  (test 0 (bit-field max-fixnum 63 1000))
  (test (- (expt 2 37) 1) (bit-field -1 (expt 2 70) (+ (expt 2 70) 37)))
  (test 0 (bit-field 5 (expt 2 70) (expt 2 71)))
  (test 0 (bit-field -1 70 70))
  (test 12345678901234567890123456789 (bit-field 12345678901234567890123456789 0 (expt 2 70))))

(test-group "bitwise-if"
  (test '() (mismatches bitwise-if
                        (lambda (m i j) (reference ior2 (reference and2 m i)
                                                   (reference (lambda (x y) (and2 (not1 x) y)) m j)))
                        (list 0 -1 min-fixnum max-fixnum (expt 2 64) (- (expt 2 100)) #x5555555555555555)
                        (list 0 -1 min-fixnum (- (expt 2 64) 1) 12345678901234567890123456789)
                        (list -1 max-fixnum (expt 2 64) -98765432109876543210987654321))))

(test-group "the Scheme procedures at the ends"
  (test #t (any-bit-set? min-fixnum -1))
  (test #f (any-bit-set? (expt 2 64) max-fixnum))
  (test #t (every-bit-set? (- (expt 2 64)) min-fixnum))
  (test #f (every-bit-set? (expt 2 64) max-fixnum))
  (test 1 (bit-swap 0 63 (expt 2 63)))
  (test 1 (bit-swap 0 64 (expt 2 64)))
  (test #t (bit-field-any? min-fixnum 63 64))
  (test #f (bit-field-any? max-fixnum 63 200))
  (test #t (bit-field-every? -1 0 200))
  (test #f (bit-field-every? max-fixnum 0 64))
  (test 0 (bit-field-clear max-fixnum 0 63))
  (test (- -1 (expt 2 63)) (bit-field-clear -1 63 64))
  (test (- (expt 2 64) 1) (bit-field-set 0 0 64))
  (test -1 (bit-field-set min-fixnum 0 63))
  (test (- (expt 2 64) 1) (bit-field-replace max-fixnum 1 63 64))
  (test min-fixnum (bit-field-replace-same -1 min-fixnum 0 63))
  (test 1 (bit-field-rotate (expt 2 63) 1 0 64))
  (test (expt 2 63) (bit-field-rotate 1 -1 0 64))
  (test (+ (expt 2 64) 1) (bit-field-rotate (+ (expt 2 64) (expt 2 63)) 1 0 64))
  (test 6 (bit-field-rotate 6 3 2 2))
  (test (expt 2 63) (bit-field-reverse 1 0 64))
  (test 1 (bit-field-reverse (expt 2 63) 0 64))
  (test (- (expt 2 64) 2) (bit-field-reverse (- (expt 2 64) 1 (expt 2 63)) 0 64)))

(test-group "bits, lists, vectors, folds and generators past 64 bits"
  (define big (+ (expt 2 70) (expt 2 63) 1))
  (test 71 (length (bits->list big)))
  (test '(#t #f #t) (let ((l (bits->list big))) (list (list-ref l 0) (list-ref l 1) (list-ref l 63))))
  (test big (list->bits (bits->list big)))
  (test big (vector->bits (bits->vector big)))
  (test (- (expt 2 64) 1) (apply bits (bits->list -1 64)))
  (test '(#f #t #t #t) (list-tail (bits->list min-fixnum 66) 62))
  (test (expt 2 63) (list->bits (append (make-list 63 #f) '(#t))))
  (test 3 (bitwise-fold (lambda (b n) (if b (+ n 1) n)) 0 big))
  (test 63 (bitwise-fold (lambda (b n) (if b n (+ n 1))) 0 min-fixnum))
  (test 64 (let ((count 0))
             (bitwise-for-each (lambda (b) (if b (set! count (+ count 1)))) (- (expt 2 64) 1))
             count))
  (test (expt 2 64) (bitwise-unfold (lambda (i) (> i 64)) (lambda (i) (= i 64)) (lambda (i) (+ i 1)) 0))
  (test '(#t #t #t #t)
        (let ((g (make-bitwise-generator min-fixnum)))
          (let skip ((i 0)) (when (< i 63) (g) (skip (+ i 1))))
          (list (g) (g) (g) (g)))))

(test-group "errors"
  (test "bitwise-and: argument 2 is not an exact integer" (error-message (lambda () (bitwise-and 1 1.5))))
  (test "bitwise-ior: argument 1 is not an exact integer" (error-message (lambda () (bitwise-ior 'a 1))))
  (test "bitwise-xor: argument 3 is not an exact integer" (error-message (lambda () (bitwise-xor 1 (expt 2 70) 1/2))))
  (test "bitwise-not: argument 1 is not an exact integer" (error-message (lambda () (bitwise-not 2.0))))
  (test "bit-count: argument 1 is not an exact integer" (error-message (lambda () (bit-count "1"))))
  (test "integer-length: argument 1 is not an exact integer" (error-message (lambda () (integer-length #t))))
  (test "first-set-bit: argument 1 is not an exact integer" (error-message (lambda () (first-set-bit 1.0))))
  (test "arithmetic-shift: argument 2 is not an exact integer" (error-message (lambda () (arithmetic-shift 1 1.0))))
  (test "arithmetic-shift: argument 2 is not a shift count below 2^31 (of a nonzero integer)"
        (error-message (lambda () (arithmetic-shift 1 (expt 2 70)))))
  (test "bit-set?: argument 1 is not a non-negative exact integer" (error-message (lambda () (bit-set? -1 5))))
  (test "bit-set?: argument 2 is not an exact integer" (error-message (lambda () (bit-set? 1 'x))))
  (test "copy-bit: argument 1 is not a non-negative exact integer" (error-message (lambda () (copy-bit -1 5 #t))))
  (test "copy-bit: argument 3 is not a boolean" (error-message (lambda () (copy-bit 1 5 1))))
  (test "copy-bit: argument 1 is not a bit index below 2^31 (to change that bit)"
        (error-message (lambda () (copy-bit (expt 2 70) 5 #t))))
  (test "bit-field: argument 2 is not a non-negative exact integer" (error-message (lambda () (bit-field 5 -1 3))))
  (test "bit-field: argument 3 is not an exact integer not less than argument 2"
        (error-message (lambda () (bit-field 5 3 2))))
  (test "bitwise-if: argument 3 is not an exact integer" (error-message (lambda () (bitwise-if 1 2 3.5)))))

(test-end "srfi-151-edges")
