;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 u32) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, renamed on
;; import to the %hvector names it uses and on export to the type's.
(define-library (srfi 160 u32)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-u32vector %srfi-160-u32vector %srfi-160-u32vector?
                        %srfi-160-u32vector-length %srfi-160-u32vector-ref %srfi-160-u32vector-set!
                        %srfi-160-u32vector->list %srfi-160-list->u32vector %srfi-160-u32vector-copy
                        %srfi-160-u32vector-copy! %srfi-160-u32vector-fill! %srfi-160-u32vector-append
                        %srfi-160-u32vector->vector %srfi-160-vector->u32vector %srfi-160-u32?)
                  (%srfi-160-make-u32vector make-%hvector)
                  (%srfi-160-u32vector %hvector)
                  (%srfi-160-u32vector? %hvector?)
                  (%srfi-160-u32vector-length %hvector-length)
                  (%srfi-160-u32vector-ref %hvector-ref)
                  (%srfi-160-u32vector-set! %hvector-set!)
                  (%srfi-160-u32vector->list %hvector->list)
                  (%srfi-160-list->u32vector list->%hvector)
                  (%srfi-160-u32vector-copy %hvector-copy)
                  (%srfi-160-u32vector-copy! %hvector-copy!)
                  (%srfi-160-u32vector-fill! %hvector-fill!)
                  (%srfi-160-u32vector-append %hvector-append)
                  (%srfi-160-u32vector->vector %hvector->vector)
                  (%srfi-160-vector->u32vector vector->%hvector)
                  (%srfi-160-u32? %h?)))
  ;; Constructors
  (export
   (rename make-%hvector make-u32vector)
   (rename %hvector u32vector)
   (rename %hvector-unfold u32vector-unfold)
   (rename %hvector-unfold-right u32vector-unfold-right)
   (rename %hvector-copy u32vector-copy)
   (rename %hvector-reverse-copy u32vector-reverse-copy)
   (rename %hvector-append u32vector-append)
   (rename %hvector-concatenate u32vector-concatenate)
   (rename %hvector-append-subvectors u32vector-append-subvectors))
  ;; Predicates
  (export
   (rename %h? u32?)
   (rename %hvector? u32vector?)
   (rename %hvector-empty? u32vector-empty?)
   (rename %hvector= u32vector=))
  ;; Selectors
  (export
   (rename %hvector-ref u32vector-ref)
   (rename %hvector-length u32vector-length))
  ;; Iteration
  (export
   (rename %hvector-take u32vector-take)
   (rename %hvector-take-right u32vector-take-right)
   (rename %hvector-drop u32vector-drop)
   (rename %hvector-drop-right u32vector-drop-right)
   (rename %hvector-segment u32vector-segment)
   (rename %hvector-fold u32vector-fold)
   (rename %hvector-fold-right u32vector-fold-right)
   (rename %hvector-map u32vector-map)
   (rename %hvector-map! u32vector-map!)
   (rename %hvector-for-each u32vector-for-each)
   (rename %hvector-count u32vector-count)
   (rename %hvector-cumulate u32vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while u32vector-take-while)
   (rename %hvector-take-while-right u32vector-take-while-right)
   (rename %hvector-drop-while u32vector-drop-while)
   (rename %hvector-drop-while-right u32vector-drop-while-right)
   (rename %hvector-index u32vector-index)
   (rename %hvector-index-right u32vector-index-right)
   (rename %hvector-skip u32vector-skip)
   (rename %hvector-skip-right u32vector-skip-right)
   (rename %hvector-any u32vector-any)
   (rename %hvector-every u32vector-every)
   (rename %hvector-partition u32vector-partition)
   (rename %hvector-filter u32vector-filter)
   (rename %hvector-remove u32vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! u32vector-set!)
   (rename %hvector-swap! u32vector-swap!)
   (rename %hvector-fill! u32vector-fill!)
   (rename %hvector-reverse! u32vector-reverse!)
   (rename %hvector-copy! u32vector-copy!)
   (rename %hvector-reverse-copy! u32vector-reverse-copy!)
   (rename %hvector-unfold! u32vector-unfold!)
   (rename %hvector-unfold-right! u32vector-unfold-right!))
  ;; Conversion
  (export
   (rename %hvector->list u32vector->list)
   (rename list->%hvector list->u32vector)
   (rename reverse-%hvector->list reverse-u32vector->list)
   (rename reverse-list->%hvector reverse-list->u32vector)
   (rename %hvector->vector u32vector->vector)
   (rename vector->%hvector vector->u32vector))
  ;; Misc
  (export
   (rename make-%hvector-generator make-u32vector-generator)
   (rename %hvector-comparator u32vector-comparator)
   (rename write-%hvector write-u32vector))
  (include "160/at-impl.scm"))
