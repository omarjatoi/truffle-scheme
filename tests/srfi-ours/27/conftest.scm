;; SRFI 27's own test, tests/srfi/27/reference/conftest.scm (the sample's "confidence tests"), as
;; an R7RS program: upstream wrote it for a Scheme 48 top level, so this imports what it uses and
;; includes it, unedited (tests/srfi/README.md). Its last lines run check-basics-1: large integers,
;; reals, the state read and set back, randomize! and pseudo-randomize!; counted by its end.
;; Its check-mrg32k3a, which it doesn't run, sums 10^7 reals: mrg32k3a.scm checks what it checks,
;; with 10^5. ascii->char is Scheme 48's, which only its write-diehard uses.
(import (scheme base) (scheme write) (scheme file) (scheme eval) (scheme repl) (srfi 27))
(define (ascii->char n) (integer->char n))
(include "reference/conftest.scm")
