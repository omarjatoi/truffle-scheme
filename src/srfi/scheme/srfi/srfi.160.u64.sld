;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 u64) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22f63c1, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, renamed on
;; import to the %hvector names it uses and on export to the type's.
(define-library (srfi 160 u64)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-u64vector %srfi-160-u64vector %srfi-160-u64vector?
                        %srfi-160-u64vector-length %srfi-160-u64vector-ref %srfi-160-u64vector-set!
                        %srfi-160-u64vector->list %srfi-160-list->u64vector %srfi-160-u64vector-copy
                        %srfi-160-u64vector-copy! %srfi-160-u64vector-fill! %srfi-160-u64vector-append
                        %srfi-160-u64vector->vector %srfi-160-vector->u64vector %srfi-160-u64?)
                  (%srfi-160-make-u64vector make-%hvector)
                  (%srfi-160-u64vector %hvector)
                  (%srfi-160-u64vector? %hvector?)
                  (%srfi-160-u64vector-length %hvector-length)
                  (%srfi-160-u64vector-ref %hvector-ref)
                  (%srfi-160-u64vector-set! %hvector-set!)
                  (%srfi-160-u64vector->list %hvector->list)
                  (%srfi-160-list->u64vector list->%hvector)
                  (%srfi-160-u64vector-copy %hvector-copy)
                  (%srfi-160-u64vector-copy! %hvector-copy!)
                  (%srfi-160-u64vector-fill! %hvector-fill!)
                  (%srfi-160-u64vector-append %hvector-append)
                  (%srfi-160-u64vector->vector %hvector->vector)
                  (%srfi-160-vector->u64vector vector->%hvector)
                  (%srfi-160-u64? %h?)))
  ;; Constructors
  (export
   (rename make-%hvector make-u64vector)
   (rename %hvector u64vector)
   (rename %hvector-unfold u64vector-unfold)
   (rename %hvector-unfold-right u64vector-unfold-right)
   (rename %hvector-copy u64vector-copy)
   (rename %hvector-reverse-copy u64vector-reverse-copy)
   (rename %hvector-append u64vector-append)
   (rename %hvector-concatenate u64vector-concatenate)
   (rename %hvector-append-subvectors u64vector-append-subvectors))
  ;; Predicates
  (export
   (rename %h? u64?)
   (rename %hvector? u64vector?)
   (rename %hvector-empty? u64vector-empty?)
   (rename %hvector= u64vector=))
  ;; Selectors
  (export
   (rename %hvector-ref u64vector-ref)
   (rename %hvector-length u64vector-length))
  ;; Iteration
  (export
   (rename %hvector-take u64vector-take)
   (rename %hvector-take-right u64vector-take-right)
   (rename %hvector-drop u64vector-drop)
   (rename %hvector-drop-right u64vector-drop-right)
   (rename %hvector-segment u64vector-segment)
   (rename %hvector-fold u64vector-fold)
   (rename %hvector-fold-right u64vector-fold-right)
   (rename %hvector-map u64vector-map)
   (rename %hvector-map! u64vector-map!)
   (rename %hvector-for-each u64vector-for-each)
   (rename %hvector-count u64vector-count)
   (rename %hvector-cumulate u64vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while u64vector-take-while)
   (rename %hvector-take-while-right u64vector-take-while-right)
   (rename %hvector-drop-while u64vector-drop-while)
   (rename %hvector-drop-while-right u64vector-drop-while-right)
   (rename %hvector-index u64vector-index)
   (rename %hvector-index-right u64vector-index-right)
   (rename %hvector-skip u64vector-skip)
   (rename %hvector-skip-right u64vector-skip-right)
   (rename %hvector-any u64vector-any)
   (rename %hvector-every u64vector-every)
   (rename %hvector-partition u64vector-partition)
   (rename %hvector-filter u64vector-filter)
   (rename %hvector-remove u64vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! u64vector-set!)
   (rename %hvector-swap! u64vector-swap!)
   (rename %hvector-fill! u64vector-fill!)
   (rename %hvector-reverse! u64vector-reverse!)
   (rename %hvector-copy! u64vector-copy!)
   (rename %hvector-reverse-copy! u64vector-reverse-copy!)
   (rename %hvector-unfold! u64vector-unfold!)
   (rename %hvector-unfold-right! u64vector-unfold-right!))
  ;; Conversion
  (export
   (rename %hvector->list u64vector->list)
   (rename list->%hvector list->u64vector)
   (rename reverse-%hvector->list reverse-u64vector->list)
   (rename reverse-list->%hvector reverse-list->u64vector)
   (rename %hvector->vector u64vector->vector)
   (rename vector->%hvector vector->u64vector))
  ;; Misc
  (export
   (rename make-%hvector-generator make-u64vector-generator)
   (rename %hvector-comparator u64vector-comparator)
   (rename write-%hvector write-u64vector))
  (include "160/at-impl.scm"))
