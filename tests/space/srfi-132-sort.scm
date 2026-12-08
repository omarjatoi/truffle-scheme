(import (scheme base) (scheme process-context) (scheme write) (srfi 132))

;; M15-11: SRFI 132's sorts and merges on a million elements: list-sort and list-stable-sort, their
;; linear-update forms, vector-sort! and vector-stable-sort!, and list-merge and list-merge! of two
;; half-million lists, in pseudo-random, sorted and reversed orders. `//tests:space` runs this under
;; -Xss256k, where none may take Java stack in proportion to its input: the sample's sorts recurse
;; log n deep, and its list merges, which recursed once per element, loop here (132/lmsort.scm).
;; Prints the length when every result is right.
(define n 1000000)

(define (pseudo-random-list n)
  (let loop ((i 0) (x 7) (acc '()))
    (if (= i n)
        acc
        (let ((x (modulo (+ (* x 1103515245) 12345) 2147483648)))
          (loop (+ i 1) x (cons x acc))))))
(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))

(define (check name ok)
  (if (not ok)
      (begin (display name) (display " is wrong") (newline) (exit 1))))

(define (sorted-list? l)
  (or (null? l) (let loop ((x (car l)) (l (cdr l))) (or (null? l) (and (<= x (car l)) (loop (car l) (cdr l)))))))
(define (sorted-vector? v)
  (let loop ((i 1)) (or (>= i (vector-length v)) (and (<= (vector-ref v (- i 1)) (vector-ref v i)) (loop (+ i 1))))))

(for-each
 (lambda (order input)
   (define (named name) (string-append name " of " order))
   (let ((l (list-sort < input)))
     (check (named "list-sort") (and (= (length l) n) (sorted-list? l))))
   (let ((l (list-stable-sort < input)))
     (check (named "list-stable-sort") (and (= (length l) n) (sorted-list? l))))
   (let ((l (list-sort! < (list-copy input))))
     (check (named "list-sort!") (and (= (length l) n) (sorted-list? l))))
   (let ((l (list-stable-sort! < (list-copy input))))
     (check (named "list-stable-sort!") (and (= (length l) n) (sorted-list? l))))
   (let ((v (list->vector input)))
     (vector-sort! < v)
     (check (named "vector-sort!") (sorted-vector? v)))
   (let ((v (list->vector input)))
     (vector-stable-sort! < v)
     (check (named "vector-stable-sort!") (sorted-vector? v))))
 '("pseudo-random" "sorted" "reversed")
 (list (pseudo-random-list n) (iota n) (reverse (iota n))))

(define evens (let loop ((i (- n 2)) (acc '())) (if (< i 0) acc (loop (- i 2) (cons i acc)))))
(define odds (map (lambda (x) (+ x 1)) evens))
(check "list-merge" (equal? (list-merge < evens odds) (iota n)))
(check "list-merge!" (equal? (list-merge! < (list-copy evens) (list-copy odds)) (iota n)))

(display n)
(newline)
