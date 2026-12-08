;; SRFI 8, receive: Binding to multiple values (design.md D21; docs/srfi.md): the SRFI document's
;; reference implementation, 8/receive.scm. This is the one public receive: the local one SRFI 1's
;; port defines (1/srfi-1-reference.scm) is not exported.
(define-library (srfi 8)
  (import (scheme base))
  (export receive)
  (include "8/receive.scm"))
