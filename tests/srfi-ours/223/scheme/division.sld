;; A (scheme division) shim for SRFI 223's own test (tests/srfi/223/test.scm), which imports it,
;; and which no driver could run as it is without it: test-only, on the library path of SRFI 223's
;; tests alone. R7RS-large's libraries stay out of the implementation (design.md D21, "Scope"), so
;; this is the part of (scheme division), SRFI 141's procedures, that the test uses: R7RS-small's
;; floor and truncate divisions, and ceiling-quotient, in portable R7RS (tests/srfi-ours/README.md:
;; a shim lacking a binding a test uses gets it).
(define-library (scheme division)
  (import (scheme base))
  (export floor/ floor-quotient floor-remainder truncate/ truncate-quotient truncate-remainder
          ceiling-quotient)
  (begin
    ;; SRFI 141: the quotient rounded towards positive infinity.
    (define (ceiling-quotient n d)
      (- (floor-quotient (- n) d)))))
