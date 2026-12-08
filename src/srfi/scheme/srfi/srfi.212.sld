;; SRFI 212, Aliases (design.md D3, "Aliases"; D21; docs/srfi.md): the expander's core form alias,
;; re-exported from (r7rs %primitives) under a SRFI primitive's name and renamed here.
(define-library (srfi 212)
  (import (only (r7rs %primitives) %srfi-212-alias))
  (export (rename %srfi-212-alias alias)))
