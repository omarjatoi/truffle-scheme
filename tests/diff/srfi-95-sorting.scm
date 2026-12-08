;; SRFI 95 against chibi-scheme's: sorted?, merge, merge!, sort and sort!, with and without a
;; key, on lists and vectors, and with equal keys, which these stable procedures keep in order.
;; What the SRFI leaves to the implementation is left out: the results of the procedures whose
;; result is unspecified, and which pairs merge! and sort! re-use. Two departures of chibi's are
;; left out, which tests/srfi-ours/95/sort.scm checks of ours: its merge and merge! put list2's
;; element first among equal ones, where SRFI 95's "These procedures are stable" (its sample puts
;; list1's first); and its sorted?, sort and sort! reject a string, where SRFI 95's sort "Accepts a
;; list or array (including vectors and strings)".
(import (scheme base) (scheme char) (scheme write) (srfi 95))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; Pairs (key . tag) with equal keys.
(define pairs '((3 . a) (1 . b) (2 . c) (1 . d) (3 . e) (2 . f) (1 . g)))

;; sorted?
(show (sorted? '() <))
(show (sorted? '(1 2 2 3) <))
(show (sorted? '(1 3 2) <))
(show (sorted? '#(1 2 2 3) <))
(show (sorted? '#(3 1 2) <))
(show (sorted? '(3 2 1) < -))
(show (sorted? '#((1 . x) (2 . y)) < car))

;; merge
(show (merge '(1 3 5 7) '(2 4 6) <))
(show (merge '() '(2 4 6) <))
(show (merge '(1 3) '() <))
(show (merge '((1 . a) (3 . a)) '((2 . b) (4 . b)) < car))
(show (merge '("a" "ccc") '("bb" "dddd") < string-length))

;; merge!
(show (merge! (list 1 3 5 7) (list 2 4 6) <))
(show (merge! (list 2 4) (list 1 3) <))
(show (merge! (list '(1 . a) '(3 . a)) (list '(2 . b) '(4 . b)) < car))

;; sort
(show (sort '(5 3 8 1 9 2 7) <))
(show (sort '(5 3 8 1 9 2 7) >))
(show (sort pairs < car))
(show (sort (list->vector pairs) < car))
(show (sort '#(5 3 8 1 9 2 7) <))
(show (sort '("pear" "apple" "fig" "banana") string<?))
(show (sort '("pear" "apple" "fig" "banana") < string-length))
(show (sort '() <))
(show (sort '#() <))

;; sort!
(show (sort! (list 5 3 8 1 9 2 7) <))
(show (sort! (list-copy pairs) < car))
(show (let ((v (vector 5 3 8 1 9 2 7))) (sort! v <) v))
(show (let ((v (list->vector pairs))) (sort! v < car) v))
