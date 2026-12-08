(import (scheme base) (scheme write) (srfi 8))

;; SRFI 8: receive's body is the body of the procedure call-with-values calls in tail position, so
;; its last expression is in the receive's tail position (rule 5): a million iterations, under a
;; heap a frame kept per iteration would overflow.
(define (count n acc)
  (if (= n 0)
      acc
      (receive (m . rest) (values (- n 1) (+ acc 1))
        (count m (car rest)))))

(display (count 1000000 0))
(newline)
