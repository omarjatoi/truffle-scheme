(import (scheme base) (scheme write) (srfi 156))

;; SRFI 156: is calls its last predicate in tail position, a binary one or a unary one after a
;; conjunction, and so does the procedure a placeholder makes (rule 5): a million iterations
;; through each kind in turn, under a heap a frame kept per iteration would overflow.
(define (counted n acc)
  (case (modulo n 3)
    ((0) (if (= n 0) acc (is (- n 1) counted (+ acc 1))))
    ((1) ((is _ counted (+ acc 1)) (- n 1)))
    (else (is 0 <= (- n 1) (lambda (m) (counted m (+ acc 1)))))))

(display (counted 1000000 0))
(newline)
