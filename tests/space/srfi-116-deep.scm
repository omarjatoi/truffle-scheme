(import (scheme base) (scheme process-context) (scheme write) (srfi 116))

;; M15-10: SRFI 116's non-tail-recursive procedures, as its sample implementation writes them (Olin
;; Shivers's SRFI 1 code over ipairs), on an ilist of a million elements, each recursion a million
;; deep: imap, ifilter and idelete keeping every element but the last (so neither shares the whole
;; ilist), iappend, iappend-map and ifold-right; and the conversions, which loop. `//tests:space`
;; runs this under -Xss256k, where a deep recursion moves to the heap (design.md, "Continuations: a
;; segmented stack"). Prints the length when every result is right.
(define n 1000000)
(define l (iiota n))
(define last-one (- n 1))

(define (check name ok)
  (if (not ok)
      (begin (display name) (display " is wrong") (newline) (exit 1))))

(check "list->ilist" (= (ilength (list->ilist (ilist->list l))) n))
(let ((plus (imap (lambda (x) (+ x 1)) l)))
  (check "imap" (and (= (ilength plus) n) (= (icar plus) 1) (= (ilast plus) n))))
(let ((kept (ifilter (lambda (x) (< x last-one)) l)))
  (check "ifilter" (and (= (ilength kept) last-one) (= (icar kept) 0) (= (ilast kept) (- n 2)))))
(let ((kept (idelete last-one l)))
  (check "idelete" (and (= (ilength kept) last-one) (= (ilast kept) (- n 2)))))
(check "iappend" (= (ilength (iappend l (ilist 'end))) (+ n 1)))
(let ((doubled (iappend-map (lambda (x) (ilist x x)) l)))
  (check "iappend-map" (and (= (ilength doubled) (* 2 n)) (= (ilast doubled) last-one))))
(check "ifold-right" (= (ifold-right + 0 l) (/ (* n last-one) 2)))
(check "ifold-right's order" (equal? (ilist->list (itake (ifold-right ipair '() l) 3)) '(0 1 2)))

(display (ilength l))
(newline)
