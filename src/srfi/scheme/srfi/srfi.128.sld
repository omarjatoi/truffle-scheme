;;; SPDX-FileCopyrightText: 2015 John Cowan <cowan@ccil.org>
;;;
;;; SPDX-License-Identifier: MIT

;; SRFI 128, Comparators (reduced), with SRFI 162's additions, as 162 asks (design.md D21;
;; docs/srfi.md; plan.md M15-21): John Cowan's sample implementation, from the SRFI 162
;; repository's srfi/128 (commit d6aa1223ea06), which is SRFI 128's (commit 3ec333638e78) with 162's
;; procedures and comparators and two fixes, under the SRFIs' MIT licence; each file in 128/ keeps
;; its notice and says what changed.
;;
;; Changed for truffle-scheme: the hash functions are Java primitives (SrfiHashPrimitives), so
;; that default-hash agrees with equal? and the comparators on every type of value, and ends on
;; circular and deep structure (AGENTS.md rule 4); hash-bound and hash-salt are their constants.
;; The library exports 162's pair-comparator, which the sample defines but doesn't export. Not
;; the sample's r7rs-shim.scm and complex-shim.scm, for Schemes without R7RS's procedures.
(define-library (srfi 128)
  (import (scheme base)
          (scheme case-lambda)
          (scheme char)
          (scheme complex)
          (scheme inexact)
          (rename (only (r7rs %primitives)
                        %srfi-128-boolean-hash %srfi-128-char-hash %srfi-128-char-ci-hash
                        %srfi-128-string-hash %srfi-128-string-ci-hash %srfi-128-symbol-hash
                        %srfi-128-number-hash %srfi-128-default-hash %srfi-128-default-hash-leaves)
                  (%srfi-128-boolean-hash boolean-hash)
                  (%srfi-128-char-hash char-hash)
                  (%srfi-128-char-ci-hash char-ci-hash)
                  (%srfi-128-string-hash string-hash)
                  (%srfi-128-string-ci-hash string-ci-hash)
                  (%srfi-128-symbol-hash symbol-hash)
                  (%srfi-128-number-hash number-hash)
                  (%srfi-128-default-hash %default-hash)
                  (%srfi-128-default-hash-leaves %default-hash-leaves)))
  (export comparator? comparator-ordered? comparator-hashable?)
  (export make-comparator
          make-pair-comparator make-list-comparator make-vector-comparator
          make-eq-comparator make-eqv-comparator make-equal-comparator)
  (export boolean-hash char-hash char-ci-hash
          string-hash string-ci-hash symbol-hash number-hash)
  (export make-default-comparator default-hash comparator-register-default!)
  (export comparator-type-test-predicate comparator-equality-predicate
          comparator-ordering-predicate comparator-hash-function)
  (export comparator-test-type comparator-check-type comparator-hash)
  (export hash-bound hash-salt)
  (export =? <? >? <=? >=?)
  (export comparator-if<=>)
  ;; SRFI 162
  (export comparator-max comparator-min
          comparator-max-in-list comparator-min-in-list)
  (export default-comparator boolean-comparator real-comparator
          char-comparator char-ci-comparator
          string-comparator string-ci-comparator
          pair-comparator list-comparator vector-comparator
          eq-comparator eqv-comparator equal-comparator)
  (include "128/128-impl.scm")
  (include "128/default.scm")
  (include "128/162-impl.scm"))
