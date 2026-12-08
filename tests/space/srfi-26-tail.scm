(import (scheme base) (scheme write) (srfi 26))

;; SRFI 26: the procedure cut or cute makes calls the procedure in tail position, directly or
;; through apply with a rest-slot (rule 5): a million iterations through each kind in turn, under
;; a heap a frame kept per iteration would overflow.
(define (count n acc)
  (case (modulo n 4)
    ((0) (if (= n 0) acc ((cut count <> (+ acc 1)) (- n 1))))
    ((1) ((cute count <> (+ acc 1)) (- n 1)))
    ((2) ((cut count <...>) (- n 1) (+ acc 1)))
    (else ((cute <> <...>) count (- n 1) (+ acc 1)))))

(display (count 1000000 0))
(newline)
