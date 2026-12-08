;; SRFI 51, Handling rest list (design.md D21; docs/srfi.md): the SRFI document's implementation,
;; 51/rest-values.scm, unchanged. Its procedure, rest-values, and its eight checking macros;
;; caller-arg-and and caller-arg-or are its helpers, and common is a literal of arg-ands and
;; arg-ors, unbound here, so a program's unbound common matches it.
(define-library (srfi 51)
  (import (scheme base)
          (only (srfi 1) every append-reverse))
  (export rest-values
          arg-and arg-ands err-and err-ands
          arg-or arg-ors err-or err-ors)
  (include "51/rest-values.scm"))
