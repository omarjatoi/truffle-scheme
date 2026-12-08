;; SRFI 95's tests: chibi-scheme 0.12's lib/srfi/95/test.sld, adapted, then ours.
;;
;; chibi's test is what plan.md M15-11 names for SRFI 95, whose repository has none, but it can't be
;; vendored as it is: it writes pure imaginary numbers as 2i, 3i and 4i, which R7RS's number syntax
;; (§7.1.1) spells +2i, +3i and +4i, so our reader stops at the first. Its 35 tests are here as
;; they are but for those three numbers, under its notice:
;;
;;   Copyright (c) 2009-2021 Alex Shinn. All rights reserved. BSD-3-Clause: chibi-scheme's
;;   COPYING, as tests/srfi/1/COPYING has it.
;;
;; Its tests sort without a less?, chibi's extension, which (srfi 95) takes too (95/sort.scm).
;; Ours follow: merge, merge!, sorted? and sort! (chibi's test calls only sort), keys, the SRFI's
;; errors, and strings and stable merges, where chibi departs from the SRFI
;; (tests/diff/srfi-95-sorting.scm's header).
(import (scheme base) (scheme char) (scheme complex) (scheme write) (chibi test) (srfi 95))

(define (call-with-output-string proc)
  (let ((port (open-output-string)))
    (proc port)
    (get-output-string port)))

(test-begin "srfi-95: sorting")

;;; chibi-scheme's tests.

(test "sort null" '() (sort '()))
(test "sort null <" '() (sort '() <))
(test "sort null < car" '() (sort '() < car))
(test "sort equal list" '(0 0 0 0 0 0 0 0 0) (sort '(0 0 0 0 0 0 0 0 0)))
(test "sort equal list cmp" '(0 0 0 0 0 0 0 0 0)
  (sort '(0 0 0 0 0 0 0 0 0) (lambda (a b) (< a b))))
(test "sort ordered list" '(1 2 3 4 5 6 7 8 9) (sort '(1 2 3 4 5 6 7 8 9)))
(test "sort reversed list" '(1 2 3 4 5 6 7 8 9) (sort '(9 8 7 6 5 4 3 2 1)))
(test "sort random list 1" '(1 2 3 4 5 6 7 8 9) (sort '(7 5 2 8 1 6 4 9 3)))
(test "sort random list 2" '(1 2 3 4 5 6 7 8) (sort '(5 3 4 1 7 6 8 2)))
(test "sort random list 3" '(1 2 3 4 5 6 7 8 9) (sort '(5 3 4 1 7 9 6 8 2)))
(test "sort short equal list" '(0 0 0) (sort '(0 0 0)))
(test "sort short random list" '(1 2 3) (sort '(2 1 3)))
(test "sort short random list cmp" '(1 2 3) (sort '(2 1 3) (lambda (a b) (< a b))))
(test "sort numeric list <" '(1 2 3 4 5 6 7 8 9)
  (sort '(7 5 2 8 1 6 4 9 3) <))
(test "sort numeric list < car" '((1) (2) (3) (4) (5) (6) (7) (8) (9))
  (sort '((7) (5) (2) (8) (1) (6) (4) (9) (3)) < car))
(test "sort list (lambda (a b) (< (car a) (car b)))"
    '((1) (2) (3) (4) (5) (6) (7) (8) (9))
  (sort '((7) (5) (2) (8) (1) (6) (4) (9) (3))
        (lambda (a b) (< (car a) (car b)))))
(test "sort 1-char symbols" '(a b c d e f g h i j k)
  (sort '(h b k d a c j i e g f)))
(test "sort short symbols" '(a aa b c d e ee f g h i j k)
  (sort '(h b aa k d a ee c j i e g f)))
(test "sort long symbol"
    '(a aa b bzzzzzzzzzzzzzzzzzzzzzzz c d e ee f g h i j k)
  (sort '(h b aa k d a ee c j i bzzzzzzzzzzzzzzzzzzzzzzz e g f)))
(test "sort long symbols"
    '(a aa b bzzzzzzzzzzzzzzzzzzzzzzz czzzzzzzzzzzzz dzzzzzzzz e ee f g h i j k)
  (sort '(h b aa k dzzzzzzzz a ee czzzzzzzzzzzzz j i bzzzzzzzzzzzzzzzzzzzzzzz e g f)))
(test "sort strings"
    '("ape" "bear" "cat" "dog" "elephant" "fox" "goat" "hawk")
  (sort '("elephant" "cat" "dog" "ape" "goat" "fox" "hawk" "bear")))
(test "sort strings string-ci<?"
    '("ape" "Bear" "CaT" "DOG" "elephant" "Fox" "GoAt" "HAWK")
  (sort '("elephant" "CaT" "DOG" "ape" "GoAt" "Fox" "HAWK" "Bear")
        string-ci<?))

(test "sort lists"
    '((chibi) (scheme r5rs) (scheme write))
  (sort '((chibi) (scheme r5rs) (scheme write))
        (lambda (a b)
          (string<? (call-with-output-string (lambda (out) (write a out)))
                    (call-with-output-string (lambda (out) (write b out)))))))

(test "sort numeric inexact vector <" '#(1.1 2.2 3.3 4.4 5.5 6.6 7.7 8.8 9.9)
  (sort '#(7.7 5.5 2.2 8.8 1.1 6.6 4.4 9.9 3.3) <))
(test "sort numeric signed inexact vector <"
    '#(-9.9 -7.7 -5.5 -3.3 -1.1 2.2 4.4 6.6 8.8)
  (sort '#(-7.7 -5.5 2.2 8.8 -1.1 6.6 4.4 -9.9 -3.3) <))
(test "sort numeric same whole number inexact vector"
    '#(-5.2155
       -4.3817
       -4.3055
       -4.0415
       -3.5883
       -3.5714
       -3.4059
       -2.7829
       -2.6406
       -2.4985
       -2.4607
       -1.2487
       -0.537800000000001
       -0.481999999999999
       -0.469100000000001
       -0.0932999999999993
       0.0066999999999986)
  (sort '#(-5.2155
           -3.5714
           -4.3817
           -3.5883
           -4.3055
           -2.4985
           -4.0415
           -3.4059
           -0.0932999999999993
           -0.537800000000001
           -2.6406
           -0.481999999999999
           -2.7829
           -2.4607
           -1.2487
           -0.469100000000001
           0.0066999999999986)
        <))

(test "sort watson no dups"
    '#(-0.3096 -0.307000000000002 -0.303800000000003 -0.301600000000001
               -0.300599999999999 -0.3003 -0.3002 -0.2942)
  (sort '#(-0.3096 -0.307000000000002 -0.303800000000003 -0.301600000000001
                   -0.300599999999999 -0.2942 -0.3003 -0.3002)))

(test "sort watson"
    '#(-0.3096 -0.307000000000002 -0.303800000000003 -0.301600000000001
               -0.300599999999999 -0.3003 -0.3003 -0.3002 -0.2942)
  (sort '#(-0.3096 -0.307000000000002 -0.303800000000003 -0.301600000000001
                   -0.300599999999999 -0.2942 -0.3003 -0.3003 -0.3002)))

(test "sort ratios" '(1/5 1/4 1/3 2/5 1/2 3/5 2/3 3/4 4/5)
  (sort '(1/2 1/3 1/4 1/5 2/3 3/4 2/5 3/5 4/5)))

(test "sort complex" '(1+1i 1+2i 1+3i 2+2i 3+3i 4+4i 5+5i 6+6i 7+7i 8+8i 9+9i)
  (sort '(7+7i 1+2i 5+5i 2+2i 8+8i 1+1i 6+6i 4+4i 9+9i 1+3i 3+3i)))

(test "sort mixed exactness" '(1 1.5 2 3)
  (sort '(1 2 3 1.5) <))

(test "sort integer and rational" '(1 2 5/2 3)
  (sort '(1 2 3 5/2) <))

(test "sort various mixed" '(3 3.14 355/113 22/7 4)
  (sort '(355/113 4 22/7 3 3.14)))

;; (test "sort complex" '(3 3.14 355/113 22/7 3.14+0.0i 3.14+3.14i)
;;   (sort '(3.14+3.14i 355/113 3 22/7 3.14+0.0i 3.14)))

(test "sort stable" '((0 2) (0 3) (0 4) (1 1) (1 2) (1 3) (2 1) (2 2))
  (sort '((1 1) (0 2) (1 2) (2 1) (0 3) (2 2) (0 4) (1 3)) < car))

(test "sort stable complex" '(+2i +3i +4i 1+i 1+2i 2+i 2+2i)
  (sort '(1+i +2i 1+2i 2+i +3i 2+2i +4i) < real-part))

;;; Ours.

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
