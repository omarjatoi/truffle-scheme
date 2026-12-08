(import (scheme base) (scheme write) (srfi 232))

;; SRFI 232: a curried procedure applied to all its arguments evaluates its body in tail position,
;; and one applied to them in two steps calls the original through apply in tail position (rule
;; 5): a million iterations, alternately, under a heap a frame kept per iteration would overflow.
(define-curried (count n acc)
  (cond ((= n 0) acc)
        ((even? n) (count (- n 1) (+ acc 1)))
        (else ((count (- n 1)) (+ acc 1)))))

(display (count 1000000 0))
(newline)
