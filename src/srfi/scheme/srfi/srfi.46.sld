;; SRFI 46, Basic Syntax-rules Extensions: R7RS's syntax-rules, which has SRFI 46's custom
;; ellipsis and tail patterns, re-exported (design.md D21, class b; docs/srfi.md).
(define-library (srfi 46)
  (import (scheme base))
  (export syntax-rules))
