;; SRFI 156, Syntactic combiners for binary predicates (design.md D21; docs/srfi.md): the SRFI
;; document's implementation, 156/is.scm. Its placeholder _ is (scheme base)'s, re-exported: "the
;; _ symbol should not be bound to a new transformer, but instead it should be imported from
;; (scheme base) and re-exported, so that it can be renamed by the users who prefer to stick with
;; the <> symbol from SRFI-26".
(define-library (srfi 156)
  (import (scheme base))
  (export is isnt _)
  (include "156/is.scm"))
