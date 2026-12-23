(import (scheme base) (scheme write) (only (r7rs %primitives) %mark-frame %marks-depth))

;; A 1,000,000-deep non-tail recursion whose every frame has a continuation mark (design.md D4, "SRFI
;; 226 and 248"; AGENTS.md rule 4). The loop that makes a marked frame's tail calls takes Java stack
;; of its own, which the stack use has to count for the recursion to spill in time. Prints the depth,
;; as the marks are gone once the recursion has returned.
(define n 1000000)

(define (deep i)
  (if (= i n)
      (%marks-depth)
      (%mark-frame 'k i (lambda () (+ 0 (deep (+ i 1)))))))

(define depth (deep 0))
(display (- depth (%marks-depth)))
(newline)
