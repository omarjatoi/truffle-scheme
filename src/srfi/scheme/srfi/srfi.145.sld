;; SRFI 145, Assumptions (design.md D21; docs/srfi.md): the SRFI document's implementation,
;; 145/assume.scm, always checked, which the SRFI permits (the file says how).
(define-library (srfi 145)
  (import (scheme base))
  (export assume)
  (include "145/assume.scm"))
