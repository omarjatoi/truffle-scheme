;; SRFI 223, Generalized binary search procedures (design.md D21; docs/srfi.md): the sample
;; implementation, from the SRFI 223 repository's srfi-223.scm (commit 5d461200f3ce), under the
;; SRFI document's notice, which 223/srfi-223.scm keeps. Its exports are the repository's
;; srfi-223.sld's.
(define-library (srfi 223)
  (import (scheme base) (scheme case-lambda))
  (export bisect-left bisect-right bisection vector-bisect-left vector-bisect-right)
  (include "223/srfi-223.scm"))
