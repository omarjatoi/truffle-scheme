;; SRFI 134's own test, tests/srfi/134/srfi-134-tests.scm, as an R7RS program: upstream wrote it for
;; CHICKEN and a "generic R7RS implementation with SRFI 64", whose clause of its cond-expand
;; imports (srfi 1), (srfi 64), (srfi 134) and (srfi 158), so this includes it, unedited
;; (tests/srfi/README.md). That clause's checks are CHICKEN's test egg's, though: (test expected
;; expr), which SRFI 64 spells test-equal, defined here so. It also uses what CHICKEN and chibi
;; have without an import: R7RS's char-ci=?, and SRFI 8's receive, defined here as SRFI 8 does
;; until (srfi 8) is a library (plan.md M15-13). The library path finds the file.
(import (scheme base) (scheme char) (only (srfi 64) test-equal))

(define-syntax test
  (syntax-rules ()
    ((_ expected expr) (test-equal expected expr))
    ((_ name expected expr) (test-equal name expected expr))))

(define-syntax receive
  (syntax-rules ()
    ((_ formals expression body ...)
     (call-with-values (lambda () expression) (lambda formals body ...)))))

(include "srfi-134-tests.scm")
