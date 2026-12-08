;; SRFI 27 against chibi-scheme's: what the SRFI specifies of (srfi 27) where chibi follows it,
;; not the values themselves, as chibi's generator isn't MRG32k3a: integers in their range, exact,
;; for small and large ranges; reals in (0, 1), for units coarse and fine; random-source? holding
;; for sources alone; each procedure on a source. chibi departs from SRFI 27 in the rest (design.md D19), which
;; tests/srfi-ours/27/mrg32k3a.scm checks of ours:
;; - a state read and set back doesn't give the same values again, though "random-source-state-ref
;;   s" and "random-source-state-set! s state" "get and set the current state of a random source
;;   s" (the sample's conftest.scm checks it: "state get/set doesn't work");
;; - two new sources give different values, where "each random source obtained as
;;   (make-random-source) generates the same stream of values, unless the state is modified";
;; - (random-source-pseudo-randomize! s i j) seeds with i xor j, so (i, j) and (j, i) give the
;;   same stream, where it "changes the state of the random source s into the initial state of the
;;   (i, j)-th independent random source";
;; - two sources are equal?, where R7RS §6.1's equal? applies eqv? to them;
;; - an exact unit gives flonums, where "the numbers created by rand are of the same numerical type
;;   as unit".
(import (scheme base) (scheme write) (srfi 27))

(define (show label value)
  (write label)
  (display " => ")
  (write value)
  (newline))

(define (draw rand n . args)
  (let loop ((i 0) (acc '()))
    (if (= i n)
        (reverse acc)
        (loop (+ i 1) (cons (apply rand args) acc)))))

(define (all? pred xs)
  (or (null? xs) (and (pred (car xs)) (all? pred (cdr xs)))))

(define (below n)
  (lambda (x) (and (exact-integer? x) (<= 0 x) (< x n))))

;; random-integer and random-real, from default-random-source.
(show 'integers (map (lambda (n) (all? (below n) (draw random-integer 200 n)))
                     (list 1 2 3 10 1000 (expt 2 31) (expt 2 32) (expt 2 62) (expt 2 64) (expt 10 50))))
(show 'one (draw random-integer 5 1))
(show 'all-drawn (let ((seen (make-vector 5 #f)))
                   (for-each (lambda (x) (vector-set! seen x #t)) (draw random-integer 500 5))
                   seen))
(show 'reals (all? (lambda (x) (and (real? x) (inexact? x) (< 0 x 1))) (draw random-real 1000)))

;; The type.
(define s (make-random-source))
(show 'random-source? (map random-source? (list s default-random-source (vector) '() 0 "s" random-integer)))
(show 'equal (list (equal? s s) (eqv? s s) (eqv? s (make-random-source))))

;; Each procedure on a source, which then draws in its range.
(show 'procedures (let ((t (make-random-source)))
                    (random-source-randomize! t)
                    (random-source-pseudo-randomize! t 2 3)
                    (random-source-state-set! t (random-source-state-ref t))
                    (list (all? (below 10) (draw (random-source-make-integers t) 100 10))
                          (all? (lambda (x) (< 0 x 1)) (draw (random-source-make-reals t) 100)))))

;; Units.
(show 'units (map (lambda (unit)
                    (all? (lambda (x) (and (inexact? x) (< 0 x 1)))
                          (draw (random-source-make-reals (make-random-source) unit) 100)))
                  (list 0.5 0.001 1e-10 1e-20)))
