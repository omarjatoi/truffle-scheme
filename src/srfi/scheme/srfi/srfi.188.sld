;; SRFI 188, Splicing binding constructs for syntactic keywords (design.md D3, "Splicing binding
;; constructs"; D21; docs/srfi.md): the expander's core forms splicing-let-syntax and
;; splicing-letrec-syntax, re-exported from (r7rs %primitives) under a SRFI primitive's names and
;; renamed here.
(define-library (srfi 188)
  (import (only (r7rs %primitives) %srfi-188-splicing-let-syntax %srfi-188-splicing-letrec-syntax))
  (export (rename %srfi-188-splicing-let-syntax splicing-let-syntax)
          (rename %srfi-188-splicing-letrec-syntax splicing-letrec-syntax)))
