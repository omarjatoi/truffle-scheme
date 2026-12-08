;; SRFI 1, what tests/diff/srfi-1-lists.scm can't compare with chibi-scheme: the cases where
;; chibi departs from the SRFI (that file's header gives its text), the errors the reference
;; implementation signals, and continuations re-entered inside its recursions. Its import is a
;; check too: (scheme base) and (srfi 1) both export map, member, assoc and the rest, which must be
;; one binding each (R7RS §5.2).
(import (scheme base) (chibi test) (srfi 1))

(test-begin "srfi-1-departures")

;; A circular list is neither proper nor dotted.
(test #f (proper-list? (circular-list 1)))
(test #f (proper-list? (circular-list 1 2 3)))
(test #f (dotted-list? (circular-list 1)))
(test #f (dotted-list? (circular-list 1 2 3)))
(test #t (circular-list? (circular-list 1 2 3)))

;; last-pair and last of a dotted list.
(test '(2 . 3) (last-pair '(1 2 . 3)))
(test 2 (last '(1 2 . 3)))

;; lset-diff+intersection of one list: the list, and the empty intersection.
(test '((a b c) ()) (call-with-values (lambda () (lset-diff+intersection eq? '(a b c))) list))
(test '((a b c) ()) (call-with-values (lambda () (lset-diff+intersection! eq? (list 'a 'b 'c))) list))

;; Errors: a dotted list where a proper one is due, and a bad argument.
(test-error (filter even? '(1 2 . 3)))
(test-error (fold + 0 '(1 . 2)))
(test-error (take '(1 2) 'two))
(test-error (iota -1))
(test-error (list-tabulate 3 'not-a-procedure))

;; A continuation captured inside a recursion and resumed after it returned: the earlier result
;; stays as it was, and the resumed one is built afresh.
(define (resumed proc)
  (let ((k #f) (results '()))
    (let ((result (proc (lambda (x) (if (= x 2) (call/cc (lambda (c) (set! k c) x)) x)))))
      (set! results (cons result results))
      (if (= (length results) 1) (k 20))
      (reverse results))))
(test '((1 2 3) (1 20 3)) (resumed (lambda (f) (fold-right (lambda (x acc) (cons (f x) acc)) '() '(1 2 3)))))
(test '((1 2 3) (1 20 3)) (resumed (lambda (f) (filter-map f '(1 2 3)))))
(test '((1 2 3) (1 20 3)) (resumed (lambda (f) (append-map (lambda (x) (list (f x))) '(1 2 3)))))

(test-end "srfi-1-departures")
