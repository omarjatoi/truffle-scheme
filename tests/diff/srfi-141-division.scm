;; SRFI 141 against chibi-scheme's (its (scheme division), and R7RS's floor and truncate families):
;; every procedure, a line per call, on every sign of numerator and denominator up to 2^59, on
;; non-negative bignums, past our fixnum range too, and on inexact integers, alone and mixed with
;; exact ones. chibi departs from SRFI 141 in the rest (design.md D19), which
;; tests/srfi-ours/141/division.scm checks of ours:
;; - Of a bignum and a negative integer, chibi 0.12's division is wrong, and so is every family's:
;;   (floor/ 1 -9223372036854775808) is (0 9223372036854775809), where "n = dq + r" and "a nonzero r
;;   is negative iff d is negative" make it (-1 -9223372036854775807); (ceiling/ 9223372036854775807
;;   -1) is (9223372036854775807 -18446744073709551614). And floor/ negates a negative bignum
;;   denominator in place, so the same bignum passed again is positive.
;; - balanced/ by a denominator near chibi's fixnums' end, 2^61, whose intermediate results are
;;   bignums: (balanced/ -1 2305843009213693951) is (-2 4611686018427387901), where "-|d/2| <= r <
;;   |d/2|" makes it (0 -1).
;; - An inexact quotient of zero: chibi's is 0.0 where IEEE rounding of a negative ratio gives -0.0,
;;   as ours, (round/ -1.0 2.0) among them; so an inexact result is written plus 0.0 here.
(import (scheme base) (scheme write) (srfi 141))

(define small
  (list 0 1 -1 2 -2 3 -3 7 -7 8 -8 13 -13 1073741823 -1073741824
        576460752303423487 -576460752303423488))

(define big
  (list 1 2 3 7 8 13 576460752303423487 9223372036854775807 9223372036854775808
        (+ (expt 2 100) 3) (expt 3 70)))

(define inexact (list 0.0 1.0 -1.0 2.0 -2.0 3.0 -3.0 7.0 -7.0 8.0 -8.0 13.0 -13.0 7 -7 2 -3))

(define (show label value)
  (write label)
  (display " => ")
  (write value)
  (newline))

;; An inexact zero as 0.0 (above).
(define (unsigned x) (if (inexact? x) (+ x 0.0) x))

;; (name n d) and its values, a line each, for each n and nonzero d of the lists, the pairs of two
;; exact integers left out of the inexact list's (they are the others').
(define (each name proc ns ds)
  (for-each
   (lambda (n)
     (for-each
      (lambda (d)
        (if (and (not (zero? d)) (or (not (eq? ns inexact)) (inexact? n) (inexact? d)))
            (show (list name n d) (map unsigned (call-with-values (lambda () (proc n d)) list)))))
      ds))
   ns))

(define procedures
  (list (cons 'floor/ floor/) (cons 'floor-quotient floor-quotient) (cons 'floor-remainder floor-remainder)
        (cons 'ceiling/ ceiling/) (cons 'ceiling-quotient ceiling-quotient) (cons 'ceiling-remainder ceiling-remainder)
        (cons 'truncate/ truncate/) (cons 'truncate-quotient truncate-quotient)
        (cons 'truncate-remainder truncate-remainder)
        (cons 'round/ round/) (cons 'round-quotient round-quotient) (cons 'round-remainder round-remainder)
        (cons 'euclidean/ euclidean/) (cons 'euclidean-quotient euclidean-quotient)
        (cons 'euclidean-remainder euclidean-remainder)
        (cons 'balanced/ balanced/) (cons 'balanced-quotient balanced-quotient)
        (cons 'balanced-remainder balanced-remainder)))

(for-each (lambda (p) (each (car p) (cdr p) small small)) procedures)
(for-each (lambda (p) (each (car p) (cdr p) big big)) procedures)
(for-each (lambda (p) (each (car p) (cdr p) inexact inexact)) procedures)
