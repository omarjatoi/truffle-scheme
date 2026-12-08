;; SRFI 95's tests of ours, beside sort.scm's: sorted?, merge and merge!, stable merges, where
;; chibi departs from the SRFI (tests/diff/srfi-95-sorting.scm's header), and the SRFI's errors.
(import (scheme base) (chibi test) (srfi 95))

(test-begin "srfi-95: sorted? and merges, ours")

;; sorted?
(test "sorted? list" #t (sorted? '(1 2 2 3) <))
(test "sorted? list no" #f (sorted? '(1 3 2) <))
(test "sorted? vector" #t (sorted? '#(1 2 3) <))
(test "sorted? vector no" #f (sorted? '#(3 2 1) <))
(test "sorted? string" #t (sorted? "abc" char<?))
(test "sorted? empty" #t (sorted? '() <))
(test "sorted? key" #t (sorted? '(3 2 1) < -))
(test "sorted? vector key" #f (sorted? '#(1 2 3) < -))

;; merge: a fresh, stable merge (list1's element first among equals).
(let ((a (list '(1 . a) '(3 . a))) (b (list '(1 . b) '(2 . b) '(3 . b))))
  (test "merge stable" '((1 . a) (1 . b) (2 . b) (3 . a) (3 . b)) (merge a b < car))
  (test "merge list1 unchanged" '((1 . a) (3 . a)) a)
  (test "merge list2 unchanged" '((1 . b) (2 . b) (3 . b)) b))
(test "merge" '(1 2 3 4 5 6) (merge '(1 3 5) '(2 4 6) <))
(test "merge empty" '(1 2) (merge '() '(1 2) <))
(let* ((a (list 1 2)) (m (merge a '() <)))
  (test "merge fresh" #f (eq? a m)))
(let ((calls 0))
  (merge '(1 3 5) '(2 4) < (lambda (x) (set! calls (+ calls 1)) x))
  (test "merge key once per element" 5 calls))

;; merge! re-uses the pairs and returns list1 or list2.
(let* ((a (list 1 3 5)) (b (list 2 4 6)) (m (merge! a b <)))
  (test "merge!" '(1 2 3 4 5 6) m)
  (test "merge! head list1" #t (eq? m a)))
(let* ((a (list 2 4)) (b (list 1 3)) (m (merge! a b <)))
  (test "merge! list2 first" '(1 2 3 4) m)
  (test "merge! head list2" #t (eq? m b)))
(let* ((a (list "a" "ccc")) (b (list "bb" "dddd")) (m (merge! a b < string-length)))
  (test "merge! key" '("a" "bb" "ccc" "dddd") m)
  (test "merge! key head" #t (eq? m a)))

;; It is an error if the sequence is not a list or array (vectors and strings among them).
(test-error (sort 'symbol <))
(test-error (sort! 42 <))
(test-error (sorted? 'symbol <))
(test-error (merge '(1 . 2) '(3) <))
;; And the default order has none between a symbol and a number.
(test-error (sort '(a 1)))

(test-end)
