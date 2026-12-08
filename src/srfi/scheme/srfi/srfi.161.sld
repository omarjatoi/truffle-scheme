;; SRFI 161, Unifiable boxes (design.md D21, "Boxes"; docs/srfi.md; plan.md M15-52): the SRFI's
;; sample implementation, 161/161.scm, unchanged: union-find over a record of its own, with path
;; compression and union by rank, so a ubox is no box of SRFI 111's.
(define-library (srfi 161)
  (import (scheme base))
  (export ubox ubox? ubox-ref ubox-set! ubox=? ubox-unify! ubox-union! ubox-link!)
  (include "161/161.scm"))
