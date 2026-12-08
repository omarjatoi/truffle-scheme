;; SRFI 26, Notation for Specializing Parameters without Currying (design.md D21; docs/srfi.md):
;; the SRFI's reference implementation, 26/cut.scm.
(define-library (srfi 26)
  (import (scheme base))
  (export cut cute)
  (include "26/cut.scm"))
