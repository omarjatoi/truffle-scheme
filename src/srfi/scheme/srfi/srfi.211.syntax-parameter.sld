;; SRFI 211, Scheme Macro Libraries: its syntax-parameter library, whose define-syntax-parameter
;; and syntax-parameterize "are defined in SRFI 139", re-exported from (srfi 139). It is the one
;; 211 library provided (design.md D21, "The maintainer's calls"; docs/srfi.md).
(define-library (srfi 211 syntax-parameter)
  (import (srfi 139))
  (export define-syntax-parameter syntax-parameterize))
