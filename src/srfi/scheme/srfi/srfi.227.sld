;; SRFI 227, Optional Arguments (design.md D21; docs/srfi.md): the R7RS sample implementation of
;; the SRFI's repository (commit 3c1ad26f447b), its lib/srfi/227.sld, "R7RS small implementation
;; of lambda-optional, assuming an optimized case-lambda, by Daphne Preston-Kendal", whose
;; lambda-optional.scm is 227/lambda-optional.scm (the SRFI's notice, and what it does). This
;; library is that one under the SRFI's name, its let-optionals and let-optionals* unchanged: each
;; is its opt-formals' procedure applied to the list, so the body is in tail position. (srfi 227
;; definition), srfi.227.definition.sld, has define-optionals and define-optionals*.
(define-library (srfi 227)
  (import (scheme base)
          (scheme case-lambda))
  (export (rename lambda-optional opt-lambda)
          (rename lambda-optional* opt*-lambda)
          let-optionals
          let-optionals*)
  (include "227/lambda-optional.scm")
  (begin
    (define-syntax let-optionals
      (syntax-rules ()
        ((_ expr opt-formals body1 ... body2)
         (apply (lambda-optional opt-formals body1 ... body2) expr))))
    (define-syntax let-optionals*
      (syntax-rules ()
        ((_ expr opt-formals body1 ... body2)
         (apply (lambda-optional* opt-formals body1 ... body2) expr))))))
