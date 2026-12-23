(import (scheme base) (scheme write) (only (r7rs %primitives) %mark-frame %marks-depth))

;; Continuation marks in tail loops (design.md D4, "SRFI 226 and 248"; AGENTS.md rule 5): a frame
;; that marks itself in tail position replaces its mark, so a million iterations that each mark the
;; frame, with a new value and through a non-tail call (which the tortures suspend the marked frame
;; at), keep one node of marks, under a heap a node kept per iteration would overflow.
(define (tail-loop n acc)
  (if (= n 0)
      (if (= (%marks-depth) 1) acc (- acc))
      (%mark-frame 'k (make-vector 8 n)
                   (lambda () (tail-loop (- n 1) (+ acc (vector-length (vector (car (list n))))))))))

;; Two procedures that call each other in tail position, each with a key of its own: the frame has
;; both, each replaced in turn.
(define (ping n acc)
  (if (= n 0)
      (if (= (%marks-depth) 1) acc (- acc))
      (%mark-frame 'ping (list n) (lambda () (pong (- n 1) (+ acc 1))))))

(define (pong n acc)
  (if (= n 0)
      (if (= (%marks-depth) 1) acc (- acc))
      (%mark-frame 'pong (list n) (lambda () (ping (- n 1) (+ acc 1))))))

(define a (tail-loop 1000000 0))
(define b (ping 1000000 0))
;; The loops' frames have returned: their nodes are gone.
(display (if (= (%marks-depth) 0) (quotient (+ a b) 2) 'leaked))
(newline)
