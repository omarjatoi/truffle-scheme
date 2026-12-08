;; SRFI 222, Compound objects (design.md D21, "Boxes"; docs/srfi.md; plan.md M15-52): the SRFI's
;; sample implementation, 222/222-impl.scm, unchanged but for the SRFI's notice, which the file
;; lacked: a record of its own over a list of the subobjects.
(define-library (srfi 222)
  (import (scheme base))
  (export make-compound compound? compound-subobjects compound-length compound-ref
          compound-map compound-map->list compound-filter compound-predicate compound-access)
  (include "222/222-impl.scm"))
