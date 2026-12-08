;; SRFI 232, Flexible curried procedures (design.md D21; docs/srfi.md): the SRFI's sample
;; implementation, 232/srfi-232.scm, which says what changed.
(define-library (srfi 232)
  (import (scheme base) (scheme case-lambda))
  (export curried define-curried)
  (include "232/srfi-232.scm"))
