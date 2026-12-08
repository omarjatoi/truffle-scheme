;;; SPDX-FileCopyrightText: 2021 Daphne Preston-Kendal
;;;
;;; SPDX-License-Identifier: MIT

;; SRFI 228, Composing Comparators (design.md D21; docs/srfi.md; plan.md M15-21): Daphne
;; Preston-Kendal's sample implementation, from the SRFI 228 repository's srfi/srfi-228.scm (commit
;; 61b25971e43c), under the SRFI's MIT licence, which 228/srfi-228.scm keeps with what changed: it
;; imports R7RS-small and (srfi 128) alone, where the sample also imports SRFI 1 and SRFI 151.
(define-library (srfi 228)
  (import (scheme base)
          (srfi 128))
  (export make-wrapper-comparator
          make-product-comparator
          make-sum-comparator
          comparator-one
          comparator-zero)
  (include "228/srfi-228.scm"))
