;; SRFI 139, Syntax parameters (design.md D3, "Syntax parameters"; D21; docs/srfi.md): the
;; expander's core forms define-syntax-parameter and syntax-parameterize, re-exported from
;; (r7rs %primitives) under a SRFI primitive's names and renamed here.
(define-library (srfi 139)
  (import (only (r7rs %primitives) %srfi-139-define-syntax-parameter %srfi-139-syntax-parameterize))
  (export (rename %srfi-139-define-syntax-parameter define-syntax-parameter)
          (rename %srfi-139-syntax-parameterize syntax-parameterize)))
