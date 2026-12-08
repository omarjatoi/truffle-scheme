;; SRFI 6, Basic String Ports: R7RS's string ports, re-exported (design.md D21, class b;
;; docs/srfi.md).
(define-library (srfi 6)
  (import (scheme base))
  (export open-input-string open-output-string get-output-string))
