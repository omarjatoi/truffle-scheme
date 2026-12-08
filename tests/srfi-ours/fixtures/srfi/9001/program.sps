;; A comment before the directive, as a vendored file's provenance header is.
#!r6rs
(import (rnrs (6)))
(define x 1)
(assert (= x 1))
(define-values (y z) (values 2 3))
(assert (equal? (list y z) '(2 3)))
;; Brackets are parentheses (R6RS 4.2.1), but in a string, a character or a comment: [
(let ([w 4] [s "[x]"] [c #\]])
  (assert (= w 4))
  (assert (equal? s (string #\[ #\x c))))
