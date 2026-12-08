;; SRFI 34, Exception Handling for Programs: R7RS's with-exception-handler, guard and raise,
;; re-exported (design.md D21, class b; docs/srfi.md).
(define-library (srfi 34)
  (import (scheme base))
  (export with-exception-handler guard raise))
