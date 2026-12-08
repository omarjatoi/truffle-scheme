;; SRFI 8, receive (ours: the SRFI has no tests of its own): its three forms of formals, from the
;; document's specification and its quicksort example; the body as a body; the values of the
;; last expression; the errors of a wrong number of values ("It is an error if <expression> does
;; not have exactly n values", "at least n values"); and a continuation captured in the
;; expression and resumed. Its import is a check too: (srfi 1) defines a receive of its own,
;; which it does not export, so this one is (srfi 8)'s.
(import (scheme base) (chibi test) (srfi 1) (srfi 8))

(test-begin "srfi-8")

;; (<variable1> ... <variablen>)
(test '(1 2 3) (receive (a b c) (values 1 2 3) (list a b c)))
(test '() (receive () (values) '()))
(test 'one (receive (x) 'one x))
;; <variable>
(test '(1 2 3) (receive all (values 1 2 3) all))
(test '() (receive all (values) all))
;; (<variable1> ... <variablen> . <variablen+1>)
(test '(1 (2 3)) (receive (a . rest) (values 1 2 3) (list a rest)))
(test '(1 2 ()) (receive (a b . rest) (values 1 2) (list a b rest)))

;; The document's example: partition's two lists.
(define (precedes pivot) (lambda (x) (< x pivot)))
(define (qsort lis)
  (if (null? lis)
      '()
      (let ((pivot (car lis)) (others (cdr lis)))
        (receive (fore aft) (partition (precedes pivot) others)
          (append (qsort fore) (cons pivot (qsort aft)))))))
(test '(1 1 2 3 4 5 6 9) (qsort '(3 1 4 1 5 9 2 6)))

;; The body is a body: definitions first, then the expressions in order.
(test '(3 (a b))
      (let ((seen '()))
        (receive (x y) (values 1 2)
          (define sum (+ x y))
          (set! seen (cons 'a seen))
          (set! seen (cons 'b seen))
          (list sum (reverse seen)))))

;; The results of the last expression are the values of the receive-expression.
(test '(2 1) (call-with-values (lambda () (receive (a b) (values 1 2) (values b a))) list))

;; Fresh locations: set! on a variable changes nothing outside.
(test '(10 1)
      (let ((v 1))
        (list (receive (v) (values v) (set! v 10) v) v)))

;; A wrong number of values.
(test-error (receive (a b) (values 1) a))
(test-error (receive (a b) (values 1 2 3) a))
(test-error (receive (a b . c) (values 1) a))

;; A continuation captured in the expression and resumed: the body runs again, with the new values.
(test '((1 2) (10 20))
      (let ((k #f) (results '()))
        (receive (a b) (call/cc (lambda (c) (set! k c) (values 1 2)))
          (set! results (cons (list a b) results))
          (if (= (length results) 1) (k 10 20))
          (reverse results))))

(test-end)
