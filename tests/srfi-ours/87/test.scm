;; SRFI 87, => in case clauses (plan.md M15-05): case, which (srfi 87) exports, from the SRFI's
;; example, imported beside (scheme base), whose binding it re-exports.
(import (scheme base) (srfi 87) (srfi :87 case) (chibi test))

(test-begin "srfi-87")

;; The SRFI's example: a symbol that is neither true nor false is the result.
(define (get-symbol-from symbol)
  (case symbol
    ((true) #t)
    ((false) #f)
    (else => (lambda (x) x))))
(test #t (get-symbol-from 'true))
(test #f (get-symbol-from 'false))
(test 'other (get-symbol-from 'other))

;; => in a clause of data: the key is the procedure's argument.
(test 10 (case 5 ((1 3 5) => (lambda (x) (* x 2))) (else 0)))
(test '(else 7) (case 7 ((1 3 5) => (lambda (x) (* x 2))) (else => (lambda (x) (list 'else x)))))
(test 'composite (case (* 2 3)
                   ((2 3 5 7) 'prime)
                   ((1 4 6 8 9) => (lambda (x) 'composite))))
;; No clause and no else: unspecified, but not an error.
(test #t (begin (case 'z ((a) => (lambda (x) x))) #t))
;; The key is evaluated once.
(test '(1 1)
      (let* ((n 0)
             (r (case (begin (set! n (+ n 1)) n) ((1) => (lambda (x) x)) (else 'no))))
        (list r n)))

(test-end)
