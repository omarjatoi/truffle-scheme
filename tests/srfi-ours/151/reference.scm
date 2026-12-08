;; Tests of SRFI 151 (ours), beside its repository's chibi-test.scm: its core operations, Java
;; primitives with a fixnum specialization and BigInteger behind it (plan.md M15-31), against a
;; reference written with R7RS's arithmetic alone (floor division by powers of two reads an integer's
;; two's complement bits), on integers at the fixnum range's ends (2^63 - 1, -2^63), just past them,
;; and on bignums of both signs, with shifts by 63, 64 and more. edges.scm has the rest: each
;; operation's ends, the Scheme procedures over them, and the errors. Two files, each compiled at
;; once well within the runner's time for a file.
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

(test-begin "srfi-151-reference")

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


(test-group "arithmetic-shift against the reference"
  (test '() (mismatches arithmetic-shift ref-shift numbers
                        '(0 1 2 31 32 62 63 64 65 100 128 -1 -2 -31 -62 -63 -64 -65 -100 -200))))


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


(test-group "bitwise-if"
  (test '() (mismatches bitwise-if
                        (lambda (m i j) (reference ior2 (reference and2 m i)
                                                   (reference (lambda (x y) (and2 (not1 x) y)) m j)))
                        (list 0 -1 min-fixnum max-fixnum (expt 2 64) (- (expt 2 100)) #x5555555555555555)
                        (list 0 -1 min-fixnum (- (expt 2 64) 1) 12345678901234567890123456789)
                        (list -1 max-fixnum (expt 2 64) -98765432109876543210987654321))))


(test-end "srfi-151-reference")
