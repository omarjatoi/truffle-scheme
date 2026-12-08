;; SRFI 147, Custom macro transformers (design.md D3, "Custom macro transformers"; D21;
;; docs/srfi.md): the expander's core forms define-syntax, let-syntax and letrec-syntax whose
;; transformer spec may be a keyword or a macro use, re-exported from (r7rs %primitives) under a
;; SRFI primitive's names and renamed here; syntax-rules is R7RS's.
(define-library (srfi 147)
  (import (only (r7rs %primitives) %srfi-147-define-syntax %srfi-147-let-syntax %srfi-147-letrec-syntax)
          (only (scheme base) syntax-rules))
  (export (rename %srfi-147-define-syntax define-syntax)
          (rename %srfi-147-let-syntax let-syntax)
          (rename %srfi-147-letrec-syntax letrec-syntax)
          syntax-rules))
