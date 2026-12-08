;; SRFI 162, Comparators sublibrary (design.md D21; docs/srfi.md; plan.md M15-21): its procedures
;; and comparators, which (srfi 128) defines and exports as the SRFI asks (srfi.128.sld,
;; 128/162-impl.scm), re-exported.
(define-library (srfi 162)
  (import (srfi 128))
  (export comparator-max comparator-min
          comparator-max-in-list comparator-min-in-list
          default-comparator boolean-comparator real-comparator
          char-comparator char-ci-comparator
          string-comparator string-ci-comparator
          pair-comparator list-comparator vector-comparator
          eq-comparator eqv-comparator equal-comparator))
