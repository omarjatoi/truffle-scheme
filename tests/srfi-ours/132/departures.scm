;; SRFI 132, what tests/diff/srfi-132-sorting.scm can't compare with chibi-scheme: the cases where
;; chibi departs from the SRFI (that file's header gives its text); the sample's sorts on inputs
;; quicksort and merge sort find hard (sorted, reversed, all equal, long), and the vector merge
;; sort's comparisons on a reversed vector, which the sample made quadratic (132/vmsort.scm says
;; what changed); and continuations re-entered inside the merges, which collect their result in a
;; loop here (132/lmsort.scm).
(import (scheme base) (scheme cxr) (chibi test) (srfi 132))

(test-begin "srfi-132-departures")

;; vector-sorted? takes a start and an end.
(test #t (vector-sorted? < '#(3 1 2 4) 1))
(test #f (vector-sorted? < '#(3 2 1 4) 1))
(test #t (vector-sorted? < '#(3 1 2 0) 1 3))
(test #f (vector-sorted? < '#(3 2 1 0) 1 3))

;; The merges are stable: lis1's element first among equal ones.
(define (key< x y) (< (car x) (car y)))
(test '((1 . a) (1 . b) (2 . a) (3 . a) (3 . b) (4 . b))
      (list-merge key< '((1 . a) (2 . a) (3 . a)) '((1 . b) (3 . b) (4 . b))))
(test '((1 . a) (1 . b) (2 . a) (3 . a) (3 . b) (4 . b))
      (list-merge! key< (list '(1 . a) '(2 . a) '(3 . a)) (list '(1 . b) '(3 . b) '(4 . b))))
(test '#((1 . a) (1 . b) (2 . a) (3 . a) (3 . b) (4 . b))
      (vector-merge key< '#((1 . a) (2 . a) (3 . a)) '#((1 . b) (3 . b) (4 . b))))

;; Inputs the sorts find hard, against a counting sort of the same keys.
(define (pseudo-random-list n seed)
  (let loop ((i 0) (x seed) (acc '()))
    (if (= i n)
        acc
        (let ((x (modulo (+ (* x 1103515245) 12345) 2147483648)))
          (loop (+ i 1) x (cons (modulo x 1000) acc))))))
(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define (counted keys)
  (let ((counts (make-vector 1000 0)))
    (for-each (lambda (k) (vector-set! counts k (+ 1 (vector-ref counts k)))) keys)
    (let loop ((k 999) (acc '()))
      (if (< k 0)
          acc
          (loop (- k 1) (append (make-list (vector-ref counts k) k) acc))))))
(define (vector-sorted l sort!)
  (let ((v (list->vector l))) (sort! < v) (vector->list v)))
(for-each
 (lambda (input)
   (let ((expected (counted input)))
     (test expected (list-sort < input))
     (test expected (list-stable-sort < input))
     (test expected (list-sort! < (list-copy input)))
     (test expected (list-stable-sort! < (list-copy input)))
     (test expected (vector->list (vector-sort < (list->vector input))))
     (test expected (vector->list (vector-stable-sort < (list->vector input))))
     (test expected (vector-sorted input vector-sort!))
     (test expected (vector-sorted input vector-stable-sort!))))
 (list (pseudo-random-list 20000 7)
       (counted (pseudo-random-list 20000 8))
       (reverse (counted (pseudo-random-list 20000 9)))
       (make-list 20000 500)
       (map (lambda (i) (modulo i 1000)) (iota 20000))))

;; Stability on many equal keys: the tags of each key stay in their order.
(let* ((input (map cons (pseudo-random-list 20000 11) (iota 20000)))
       (sorted (list-stable-sort key< input)))
  (define (stable? l)
    (or (null? l) (null? (cdr l))
        (and (or (< (caar l) (caadr l))
                 (and (= (caar l) (caadr l)) (< (cdar l) (cdadr l))))
             (stable? (cdr l)))))
  (test #t (stable? sorted))
  (test sorted (vector->list (vector-stable-sort key< (list->vector input))))
  (test sorted (list-stable-sort! key< (list-copy input))))

;; The vector merge sort takes O(n log n) comparisons on a vector with no runs, where the sample's
;; took n(n+1)/2 (132/vmsort.scm says what changed): at most 16,000 * 14 for 16,000 elements.
(let ((calls 0) (v (list->vector (reverse (iota 16000)))))
  (vector-stable-sort! (lambda (x y) (set! calls (+ calls 1)) (< x y)) v)
  (test #t (<= calls (* 16000 14)))
  (test (iota 16000) (vector->list v)))

;; vector-select! and the medians against a sort.
(let* ((input (pseudo-random-list 5001 13))
       (sorted (list->vector (list-sort < input))))
  (test (vector-ref sorted 0) (vector-select! < (list->vector input) 0))
  (test (vector-ref sorted 1234) (vector-select! < (list->vector input) 1234))
  (test (vector-ref sorted 5000) (vector-select! < (list->vector input) 5000))
  (test (vector-ref sorted 2500) (vector-find-median < (list->vector input) #f))
  (test (/ (+ (vector-ref sorted 2499) (vector-ref sorted 2500)) 2)
        (vector-find-median < (list->vector (cdr input)) #f))
  (let ((v (list->vector input)))
    (vector-separate! < v 100)
    (test (list-sort < (vector->list v 0 100)) (vector->list sorted 0 100))))

;; A continuation captured inside a merge's comparison and resumed, with the other answer, after
;; the merge returned: the earlier result stays as it was, and the resumed one is built afresh.
(define (resumed n merge)
  (let ((k #f) (results '()) (calls 0))
    (let ((result (merge (lambda (x y)
                           (set! calls (+ calls 1))
                           (if (= calls n) (call/cc (lambda (c) (set! k c) (< x y))) (< x y))))))
      (set! results (cons result results))
      (if (= (length results) 1) (k #f))
      (reverse results))))
;; The second comparison, (< 2 3), answered #f: 3 goes before 2.
(test '((1 2 3 4 5 6) (1 3 2 4 5 6))
      (resumed 2 (lambda (less) (list-merge less '(1 3 5) '(2 4 6)))))
;; The first, (< 1 2), answered #f: 2 1 3 is one run, already sorted.
(test '((1 2 3) (2 1 3))
      (resumed 1 (lambda (less) (list-stable-sort less '(2 1 3)))))

(test-end)
