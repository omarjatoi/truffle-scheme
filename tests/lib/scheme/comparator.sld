;; A (scheme comparator) shim for the SRFI tests (tests/srfi/, design.md D21 "How the tests run"):
;; R7RS-large's name for SRFI 128, which SRFI 125's own test (tests/srfi/125/tables-test.sps)
;; imports. Not a library of the implementation, which has no R7RS-large names (D21, "Scope"):
;; only the tests' library path has it. It is (srfi 128)'s bindings, re-exported.

(define-library (scheme comparator)
  (import (srfi 128))
  (export comparator? comparator-ordered? comparator-hashable?
          make-comparator make-pair-comparator make-list-comparator make-vector-comparator
          make-eq-comparator make-eqv-comparator make-equal-comparator
          boolean-hash char-hash char-ci-hash string-hash string-ci-hash symbol-hash number-hash
          make-default-comparator default-hash comparator-register-default!
          comparator-type-test-predicate comparator-equality-predicate
          comparator-ordering-predicate comparator-hash-function
          comparator-test-type comparator-check-type comparator-hash
          hash-bound hash-salt =? <? >? <=? >=? comparator-if<=>))
