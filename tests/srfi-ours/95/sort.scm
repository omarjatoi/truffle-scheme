;; SRFI 95's tests of ours, beside chibi-scheme's (chibi.scm): merge, merge!, sorted? and sort!
;; (chibi's test calls only sort), keys, the SRFI's errors, and strings and stable merges, where
;; chibi departs from the SRFI (tests/diff/srfi-95-sorting.scm's header).
(import (scheme base) (scheme char) (chibi test) (srfi 95))

(test-begin "srfi-95: sorting, ours")

;; sort keeps the sequence's type, leaves its argument alone, and calls key once per element.
(let ((v (vector 3 1 2)))
  (test "sort vector new" '#(1 2 3) (sort v <))
  (test "sort vector unchanged" '#(3 1 2) v))
(let ((l (list 3 1 2)))
  (test "sort list new" '(1 2 3) (sort l <))
  (test "sort list unchanged" '(3 1 2) l))
(test "sort string" "abcd" (sort "dbca" char<?))
(test "sort string default" "abcd" (sort "dbca"))
(test "sort string key" "AbCd" (sort "dCbA" char<? char-downcase))
(test "sort vector key" '#((1 . a) (2 . b) (2 . c) (3 . d))
  (sort (vector '(2 . b) '(3 . d) '(1 . a) '(2 . c)) < car))
(let ((calls 0))
  (sort '(5 3 9 1 7 2) < (lambda (x) (set! calls (+ calls 1)) (- x)))
  (test "sort key once per element" 6 calls))
(let ((calls 0))
  (sort (vector 5 3 9 1 7 2) < (lambda (x) (set! calls (+ calls 1)) (- x)))
  (test "sort vector key once per element" 6 calls))

;; sort! sorts in place and returns its argument; a list's first pair stays first.
(let* ((l (list 3 1 2)) (r (sort! l <)))
  (test "sort! list" '(1 2 3) r)
  (test "sort! list same head" #t (eq? l r)))
(let* ((l (list 1 2 3)) (r (sort! l >)))
  (test "sort! list reversed" '(3 2 1) r)
  (test "sort! list reversed same head" #t (eq? l r)))
(let* ((l (list 2 1)) (r (sort! l <)))
  (test "sort! list two" '(1 2) r)
  (test "sort! list two same head" #t (eq? l r)))
(let* ((l (list '(2 . b) '(1 . a) '(2 . c) '(0 . z))) (r (sort! l < car)))
  (test "sort! list key stable" '((0 . z) (1 . a) (2 . b) (2 . c)) r)
  (test "sort! list key same head" #t (eq? l r)))
(let* ((v (vector 5 4 3 2 1)) (r (sort! v <)))
  (test "sort! vector" '#(1 2 3 4 5) v)
  (test "sort! vector returned" #t (eq? v r)))
(let ((v (vector "bb" "a" "ccc")))
  (sort! v < string-length)
  (test "sort! vector key" '#("a" "bb" "ccc") v))
(let ((s (string #\c #\a #\b)))
  (sort! s char<?)
  (test "sort! string" "abc" s))
(test "sort! empty" '() (sort! '() <))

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
