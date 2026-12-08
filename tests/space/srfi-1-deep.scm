(import (scheme base) (scheme process-context) (scheme write) (srfi 1))

;; M15-09: SRFI 1's non-tail-recursive procedures, as its reference implementation writes them, on
;; a list of a million elements, each recursion a million deep: filter and delete keeping every
;; element but the last (so neither shares the whole list), append-map and fold-right.
;; `//tests:space` runs this under -Xss256k, where a deep recursion moves to the heap (design.md,
;; "Continuations: a segmented stack"). Prints the length when every result is right.
(define n 1000000)
(define l (iota n))
(define last-one (- n 1))

(define (check name ok)
  (if (not ok)
      (begin (display name) (display " is wrong") (newline) (exit 1))))

(let ((kept (filter (lambda (x) (< x last-one)) l)))
  (check "filter" (and (= (length kept) last-one) (= (car kept) 0) (= (last kept) (- n 2)))))
(let ((kept (delete last-one l)))
  (check "delete" (and (= (length kept) last-one) (= (last kept) (- n 2)))))
(let ((doubled (append-map (lambda (x) (list x x)) l)))
  (check "append-map" (and (= (length doubled) (* 2 n)) (= (last doubled) last-one))))
(check "fold-right" (= (fold-right + 0 l) (/ (* n last-one) 2)))
(check "fold-right's order" (equal? (take (fold-right cons '() l) 3) '(0 1 2)))

(display (length l))
(newline)
