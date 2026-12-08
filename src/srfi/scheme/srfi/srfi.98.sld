;; SRFI 98, An interface to access environment variables: R7RS's get-environment-variable and
;; get-environment-variables, re-exported (design.md D21, class b; docs/srfi.md).
(define-library (srfi 98)
  (import (scheme process-context))
  (export get-environment-variable get-environment-variables))
