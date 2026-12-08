;; SRFI 31, A special form rec for recursive evaluation (design.md D21; docs/srfi.md): the SRFI
;; document's implementation, 31/rec.scm.
(define-library (srfi 31)
  (import (scheme base))
  (export rec)
  (include "31/rec.scm"))
