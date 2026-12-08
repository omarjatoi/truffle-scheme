(import (scheme base) (scheme write) (srfi 2))

;; SRFI 2: and-let* keeps the tail position it is in for its body's last expression and, with no
;; body, for its last claw's expression (rule 5). Half a million iterations of each, under a heap
;; a frame kept per iteration would overflow.
(define (through-body n acc)
  (if (= n 0)
      acc
      (and-let* ((m (- n 1)) ((>= m 0)))
        (through-body m (+ acc 1)))))

(define (through-claw n acc)
  (if (= n 0)
      acc
      (and-let* ((m (- n 1)) acc ((through-claw m (+ acc 1)))))))

(display (+ (through-body 500000 0) (through-claw 500000 0)))
(newline)
