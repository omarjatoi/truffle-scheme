;; SRFI 236, Evaluating expressions in an unspecified order (design.md D21; docs/srfi.md): the
;; SRFI document's R7RS implementation, 236/independently.scm.
(define-library (srfi 236)
  (import (scheme base))
  (export independently)
  (include "236/independently.scm"))
