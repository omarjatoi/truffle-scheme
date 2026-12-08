;; SRFI 132 against chibi-scheme's: every procedure it exports, on the SRFI document's examples
;; and on inputs with equal keys, where a stable sort keeps their order. What the SRFI leaves to
;; the implementation is left out: the order of equal elements after an unstable sort, the order
;; vector-select! and vector-separate! leave a range in, the results of the procedures whose
;; result is unspecified, and whether a result shares structure with an argument. Two departures
;; of chibi's are left out, which tests/srfi-ours/132/departures.scm checks of ours: its
;; vector-sorted? takes no start and end, where SRFI 132 gives it "[start [end]]"; and its
;; list-merge and list-merge! put lis2's element first among equal ones, where SRFI 132's "an
;; element of the initial list lis1 or vector v1 will come before an equal-comparing element in
;; the second list lis2 or vector v2 in the result".
(import (scheme base) (scheme write) (srfi 132))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; Pairs (key . tag) with equal keys, and the order on their keys.
(define pairs '((3 . a) (1 . b) (2 . c) (1 . d) (3 . e) (2 . f) (1 . g)))
(define (key< x y) (< (car x) (car y)))

;; Predicates
(show (list-sorted? < '()))
(show (list-sorted? < '(1 2 2 3)))
(show (list-sorted? < '(1 3 2)))
(show (vector-sorted? < '#(1 2 2 3)))
(show (vector-sorted? < '#(3 1 2)))

;; General sorts
(show (list-sort < '(5 3 8 1 9 2 7)))
(show (list-sort > '(5 3 8 1 9 2 7)))
(show (list-stable-sort key< pairs))
(show (list-sort! < (list 5 3 8 1 9 2 7)))
(show (list-stable-sort! key< (list-copy pairs)))
(show (vector-sort < '#(5 3 8 1 9 2 7)))
(show (vector-sort < '#(5 3 8 1 9 2 7) 2))
(show (vector-sort < '#(5 3 8 1 9 2 7) 2 5))
(show (vector-stable-sort key< (list->vector pairs)))
(show (vector-stable-sort key< (list->vector pairs) 1 6))
(show (let ((v (vector 5 3 8 1 9 2 7))) (vector-sort! < v) v))
(show (let ((v (vector 5 3 8 1 9 2 7))) (vector-sort! < v 2) v))
(show (let ((v (vector 5 3 8 1 9 2 7))) (vector-sort! < v 2 5) v))
(show (let ((v (list->vector pairs))) (vector-stable-sort! key< v) v))
(show (let ((v (list->vector pairs))) (vector-stable-sort! key< v 1 6) v))
(show (list-sort < '()))
(show (vector-sort < '#()))
(show (list->string (list-sort char<? (string->list "the quick brown fox"))))
(show (list-sort string<? '("pear" "apple" "fig" "banana")))

;; Merges
(show (list-merge < '(1 3 5 7) '(2 4 6)))
(show (list-merge < '() '(1 2)))
(show (list-merge! < (list 1 3 5 7) (list 2 4 6)))
(show (vector-merge < '#(1 3 5 7) '#(2 4 6)))
(show (vector-merge key< '#((1 . a) (2 . a) (3 . a)) '#((1 . b) (3 . b) (4 . b))))
(show (vector-merge < '#(0 1 3 5 7) '#(2 4 6) 1))
(show (vector-merge < '#(0 1 3 5 7) '#(2 4 6) 1 3))
(show (vector-merge < '#(0 1 3 5 7) '#(9 2 4 6) 1 3 1))
(show (vector-merge < '#(0 1 3 5 7) '#(9 2 4 6 9) 1 3 1 4))
(show (let ((v (make-vector 7 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6)) v))
(show (let ((v (make-vector 9 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6) 2) v))
(show (let ((v (make-vector 9 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6) 2 1) v))
(show (let ((v (make-vector 9 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6) 2 1 3) v))
(show (let ((v (make-vector 9 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6) 2 1 3 1) v))
(show (let ((v (make-vector 9 0))) (vector-merge! < v '#(1 3 5 7) '#(2 4 6) 2 1 3 1 2) v))

;; Deleting duplicate neighbors (the SRFI's examples)
(show (list-delete-neighbor-dups = '(1 1 2 7 7 7 0 -2 -2)))
(show (list-delete-neighbor-dups = '()))
(show (list-delete-neighbor-dups! = (list 1 1 2 7 7 7 0 -2 -2)))
(show (list-delete-neighbor-dups! = (list 1 2 3)))
(show (vector-delete-neighbor-dups = '#(1 1 2 7 7 7 0 -2 -2)))
(show (vector-delete-neighbor-dups = '#(1 1 2 7 7 7 0 -2 -2) 3))
(show (vector-delete-neighbor-dups = '#(1 1 2 7 7 7 0 -2 -2) 3 7))
(show (vector-delete-neighbor-dups = '#()))
(show (let ((v (vector 0 0 0 1 1 2 2 3 3 4 4 5 5 6 6)))
        (cons (vector-delete-neighbor-dups! = v 3) v)))
(show (let ((v (vector 1 1 2 7 7 7 0 -2 -2)))
        (cons (vector-delete-neighbor-dups! = v) v)))
(show (let ((v (vector 1 1 2 7 7 7 0 -2 -2)))
        (cons (vector-delete-neighbor-dups! = v 1 6) v)))

;; Finding the median
(show (vector-find-median < '#() 'none))
(show (vector-find-median < '#(5 3 8 1 9) 'none))
(show (vector-find-median < '#(5 3 8 1 9 2) 'none))
(show (vector-find-median < '#(5 3 8 1 9 2) 'none list))
(show (let ((v (vector 5 3 8 1 9 2))) (list (vector-find-median! < v 'none) v)))
(show (let ((v (vector 5 3 8 1 9))) (list (vector-find-median! < v 'none) v)))
(show (let ((v (vector))) (list (vector-find-median! < v 'none) v)))

;; Selection: the element, and the range's elements as a set
(show (vector-select! < (vector 5 3 8 1 9 2 7) 0))
(show (vector-select! < (vector 5 3 8 1 9 2 7) 3))
(show (vector-select! < (vector 5 3 8 1 9 2 7) 6))
(show (let ((v (vector 5 3 8 1 9 2 7))) (list (vector-select! < v 2) (list-sort < (vector->list v)))))
(show (let ((v (vector 5 3 8 1 9 2 7)))
        (vector-separate! < v 3)
        (list (list-sort < (vector->list v 0 3)) (list-sort < (vector->list v 3)))))
(show (let ((v (vector 5 3 8 1 9 2 7)))
        (vector-separate! < v 0)
        (list-sort < (vector->list v))))
(show (let ((v (vector 5 3 8 1 9 2 7)))
        (vector-separate! < v 7)
        (list-sort < (vector->list v))))
