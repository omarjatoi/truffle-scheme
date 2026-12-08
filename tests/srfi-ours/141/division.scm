;; Tests of SRFI 141 (ours; its repository has none): every exported name, each operator by its
;; definition in the SRFI (q from n/d rounded its way, r = n - dq) on every sign of numerator and
;; denominator, on fixnums, at the fixnum range's ends, on bignums and on inexact integers; the
;; ranges each remainder keeps; and the errors: an argument that is no integer, a zero
;; denominator (plan.md M15-32).
(import (scheme base) (scheme cxr) (scheme write) (chibi test) (srfi 141))

(define (error-message thunk)
  (guard (e ((error-object? e) (error-object-message e)))
    (thunk)
    'no-error))

(define (vals thunk) (call-with-values thunk list))

(define greatest 9223372036854775807)
(define least -9223372036854775808)

;; The quotient by each operator's definition, from exact rationals.
(define (by-definition op n d)
  (let ((x (/ n d)))
    (case op
      ((floor) (floor x))
      ((ceiling) (ceiling x))
      ((truncate) (truncate x))
      ((round) (round x))
      ((euclidean) (if (> d 0) (floor x) (ceiling x)))
      ((balanced) (let ((q (round x)))
                    ;; A tie: -|d/2| <= r < |d/2|, so r = |d/2| takes the next quotient.
                    (if (= (- n (* d q)) (abs (/ d 2)))
                        (if (> d 0) (+ q 1) (- q 1))
                        q))))))

(define families
  (list (list 'floor floor/ floor-quotient floor-remainder)
        (list 'ceiling ceiling/ ceiling-quotient ceiling-remainder)
        (list 'truncate truncate/ truncate-quotient truncate-remainder)
        (list 'round round/ round-quotient round-remainder)
        (list 'euclidean euclidean/ euclidean-quotient euclidean-remainder)
        (list 'balanced balanced/ balanced-quotient balanced-remainder)))

(define integers
  (list 0 1 -1 2 -2 3 -3 5 -5 7 -7 8 -8 13 -13 greatest least (+ least 1) (+ greatest 1) (- least 1)
        (expt 2 64) (- (expt 2 64)) (+ (expt 2 100) 3) (- -3 (expt 2 100)) (expt 3 70) (- (expt 3 70))))

;; Each family agrees with its definition on every pair: its / gives the quotient and the
;; remainder, and -quotient and -remainder each one of them.
(define (agrees family)
  (let ((op (car family)) (divide (cadr family)) (quotient (caddr family)) (remainder (cadddr family)))
    (let loop ((ns integers) (bad '()))
      (if (null? ns)
          (reverse bad)
          (loop (cdr ns)
                (let inner ((ds integers) (bad bad))
                  (cond ((null? ds) bad)
                        ((zero? (car ds)) (inner (cdr ds) bad))
                        (else
                         (let* ((n (car ns)) (d (car ds))
                                (q (by-definition op n d)) (r (- n (* d q))))
                           (inner (cdr ds)
                                  (if (and (equal? (list q r) (vals (lambda () (divide n d))))
                                           (eqv? q (quotient n d))
                                           (eqv? r (remainder n d)))
                                      bad
                                      (cons (list n d) bad))))))))))))

(test-begin "srfi-141-division")

(test-group "each family agrees with its definition"
  (for-each (lambda (family) (test (list (car family) '()) (list (car family) (agrees family)))) families))

(test-group "floor"
  (test '(3 1) (vals (lambda () (floor/ 7 2))))
  (test '(-4 1) (vals (lambda () (floor/ -7 2))))
  (test '(-4 -1) (vals (lambda () (floor/ 7 -2))))
  (test '(3 -1) (vals (lambda () (floor/ -7 -2))))
  (test 3 (floor-quotient 7 2))
  (test -1 (floor-remainder 7 -2)))

(test-group "ceiling"
  (test '(4 -1) (vals (lambda () (ceiling/ 7 2))))
  (test '(-3 -1) (vals (lambda () (ceiling/ -7 2))))
  (test '(-3 1) (vals (lambda () (ceiling/ 7 -2))))
  (test '(4 1) (vals (lambda () (ceiling/ -7 -2))))
  (test '(2 0) (vals (lambda () (ceiling/ 8 4))))
  (test 4 (ceiling-quotient 7 2))
  (test 1 (ceiling-remainder -7 -2))
  ;; SRFI 141's example: the blocks of 512 bytes a file of 1000 bytes needs.
  (test 2 (ceiling-quotient 1000 512)))

(test-group "truncate"
  (test '(3 1) (vals (lambda () (truncate/ 7 2))))
  (test '(-3 -1) (vals (lambda () (truncate/ -7 2))))
  (test '(-3 1) (vals (lambda () (truncate/ 7 -2))))
  (test '(3 -1) (vals (lambda () (truncate/ -7 -2))))
  (test -3 (truncate-quotient 7 -2))
  (test -1 (truncate-remainder -7 -2)))

(test-group "round, ties to even"
  (test '(4 -1) (vals (lambda () (round/ 7 2))))
  (test '(2 1) (vals (lambda () (round/ 5 2))))
  (test '(-4 1) (vals (lambda () (round/ -7 2))))
  (test '(-2 -1) (vals (lambda () (round/ -5 2))))
  (test '(-4 -1) (vals (lambda () (round/ 7 -2))))
  (test '(4 1) (vals (lambda () (round/ -7 -2))))
  (test '(2 1) (vals (lambda () (round/ 7 3))))
  (test '(3 -1) (vals (lambda () (round/ 8 3))))
  ;; SRFI 141: the quotient of 1, 0 or -1 by a non-unit denominator is 0.
  (test '(0 0 0) (list (round-quotient 1 3) (round-quotient 0 3) (round-quotient -1 3)))
  (test 4 (round-quotient 7 2))
  (test 1 (round-remainder 5 2)))

(test-group "euclidean: 0 <= r < |d|"
  (test '(3 1) (vals (lambda () (euclidean/ 7 2))))
  (test '(-4 1) (vals (lambda () (euclidean/ -7 2))))
  (test '(-3 1) (vals (lambda () (euclidean/ 7 -2))))
  (test '(4 1) (vals (lambda () (euclidean/ -7 -2))))
  (test 4 (euclidean-quotient -7 -2))
  (test 1 (euclidean-remainder -7 -2))
  (test 4 (euclidean-remainder -1 5)))

(test-group "balanced: -|d/2| <= r < |d/2|"
  (test '(4 -1) (vals (lambda () (balanced/ 7 2))))
  (test '(-3 -1) (vals (lambda () (balanced/ -7 2))))
  (test '(-4 -1) (vals (lambda () (balanced/ 7 -2))))
  (test '(3 -1) (vals (lambda () (balanced/ -7 -2))))
  (test '(2 1) (vals (lambda () (balanced/ 7 3))))
  (test '(3 -1) (vals (lambda () (balanced/ 8 3))))
  (test 4 (balanced-quotient 7 2))
  (test -1 (balanced-remainder 7 2))
  ;; A power of 2: the remainder is the low bits as two's complement.
  (test '(1 -128) (vals (lambda () (balanced/ 128 256))))
  (test '(0 127) (vals (lambda () (balanced/ 127 256))))
  (test '(0 -128) (vals (lambda () (balanced/ -128 256)))))

(test-group "at the fixnum range's ends"
  (test (list (expt 2 63) 0) (vals (lambda () (ceiling/ least -1))))
  (test (list (expt 2 63) 0) (vals (lambda () (round/ least -1))))
  (test (list (expt 2 63) 0) (vals (lambda () (euclidean/ least -1))))
  (test (list (expt 2 63) 0) (vals (lambda () (balanced/ least -1))))
  (test (list 0 greatest) (vals (lambda () (ceiling/ greatest least))))
  (test (list 1 greatest) (vals (lambda () (ceiling/ -1 least))))
  (test (list 1 greatest) (vals (lambda () (euclidean/ -1 least))))
  (test (list 0 -1) (vals (lambda () (balanced/ -1 least))))
  (test (list -1 (+ least greatest)) (vals (lambda () (balanced/ greatest least))))
  (test (list 1 -1) (vals (lambda () (round/ greatest (+ greatest 1)))))
  (test (list (expt 2 62) 0) (vals (lambda () (round/ least -2))))
  (test (list -1 0) (vals (lambda () (euclidean/ least (- least))))))

(test-group "bignums"
  (test (list (+ (expt 2 99) 2) -1) (vals (lambda () (ceiling/ (+ (expt 2 100) 3) 2))))
  (test (list (+ (expt 2 99) 2) -1) (vals (lambda () (round/ (+ (expt 2 100) 3) 2))))
  (test (list (- -2 (expt 2 99)) 1) (vals (lambda () (euclidean/ (- -3 (expt 2 100)) 2))))
  (test (list (- -1 (expt 2 99)) -1) (vals (lambda () (balanced/ (- -3 (expt 2 100)) 2))))
  (test '(2 -1) (vals (lambda () (round/ (- (* 2 (expt 10 30)) 1) (expt 10 30)))))
  (test (list 142857142857142857142857142857 1) (vals (lambda () (balanced/ (expt 10 30) 7))))
  (test (list 0 (- (expt 10 30) 7)) (vals (lambda () (euclidean/ (- (expt 10 30) 7) (expt 10 30)))))
  (test (list 1 -7) (vals (lambda () (balanced/ (- (expt 10 30) 7) (expt 10 30)))))
  ;; A result that fits in a fixnum is one.
  (test greatest (ceiling-quotient (* 2 greatest) 2))
  (test 0 (ceiling-remainder (expt 2 70) (expt 2 64))))

(test-group "inexact integers"
  ;; SRFI 141: if any argument is inexact, the result is inexact.
  (test '(4.0 -1.0) (vals (lambda () (ceiling/ 7.0 2))))
  (test '(4.0 -1.0) (vals (lambda () (ceiling/ 7 2.0))))
  (test '(-4.0 1.0) (vals (lambda () (round/ -7.0 2.0))))
  (test '(2.0 1.0) (vals (lambda () (round/ 5.0 2.0))))
  (test '(-3.0 1.0) (vals (lambda () (euclidean/ 7.0 -2.0))))
  (test '(4.0 1.0) (vals (lambda () (euclidean/ -7.0 -2.0))))
  (test '(-4.0 -1.0) (vals (lambda () (balanced/ 7.0 -2.0))))
  (test '(3.0 -1.0) (vals (lambda () (balanced/ -7 -2.0))))
  (test 4.0 (ceiling-quotient 7.0 2.0))
  (test -1.0 (round-remainder 7.0 2.0))
  (test 1.0 (euclidean-remainder -7.0 2.0))
  (test 4.0 (balanced-quotient 7 2.0))
  (test -1.0 (balanced-remainder 7.0 2))
  (test #t (inexact? (ceiling-quotient 0 2.0)))
  (test '(4503599627370496.0 0.0) (vals (lambda () (ceiling/ 9007199254740992.0 2)))))

(test-group "errors"
  (test "ceiling/: argument 2 is not a nonzero integer (a division by zero)" (error-message (lambda () (ceiling/ 7 0))))
  (test "round-quotient: argument 2 is not a nonzero integer (a division by zero)" (error-message (lambda () (round-quotient 7 0.0))))
  (test "euclidean-remainder: argument 2 is not a nonzero integer (a division by zero)"
        (error-message (lambda () (euclidean-remainder (expt 2 70) 0))))
  (test "balanced/: argument 1 is not an integer" (error-message (lambda () (balanced/ 7.5 2))))
  (test "ceiling-quotient: argument 2 is not an integer" (error-message (lambda () (ceiling-quotient 7 1/2))))
  (test "round/: argument 1 is not an integer" (error-message (lambda () (round/ 'a 2))))
  (test "euclidean/: argument 2 is not an integer" (error-message (lambda () (euclidean/ 7 +inf.0))))
  (test "balanced-remainder: argument 1 is not an integer" (error-message (lambda () (balanced-remainder +nan.0 2)))))

(test-end "srfi-141-division")
