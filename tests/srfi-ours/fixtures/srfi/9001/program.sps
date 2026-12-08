;; A comment before the directive, as a vendored file's provenance header is.
#!r6rs
(import (rnrs (6)))
(define x 1)
(assert (= x 1))
(define-values (y z) (values 2 3))
(assert (equal? (list y z) '(2 3)))
