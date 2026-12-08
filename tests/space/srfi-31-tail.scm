(import (scheme base) (scheme write) (srfi 31))

;; SRFI 31: a procedure rec makes calls itself in tail position in constant space (rule 5), as the
;; document's "Test" has rec allow "a tail-recursive implementation": a million iterations, under
;; a heap a frame kept per iteration would overflow.
(display ((rec (loop n acc)
           (if (= n 0) acc (loop (- n 1) (+ acc 1))))
          1000000 0))
(newline)
