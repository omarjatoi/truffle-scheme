;; SRFI 197, Pipeline Operators (design.md D21; docs/srfi.md): the repository's srfi-197.sld
;; (commit 06c07a56b754) under the SRFI's name, the sample's syntax-rules version, 197/srfi-197.scm
;; (its notice, and what it does). Its chain-and expands to and-let*, which (srfi 2) exports; the
;; repository's library imports only (scheme base), as its tests include the sample into programs
;; that import (srfi 2).
(define-library (srfi 197)
  (import (scheme base)
          (srfi 2))
  (export chain chain-and chain-when chain-lambda nest nest-reverse)
  (include "197/srfi-197.scm"))
