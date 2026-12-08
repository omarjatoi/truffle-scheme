;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 u16) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22f63c1, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, renamed on
;; import to the %hvector names it uses and on export to the type's.
(define-library (srfi 160 u16)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-u16vector %srfi-160-u16vector %srfi-160-u16vector?
                        %srfi-160-u16vector-length %srfi-160-u16vector-ref %srfi-160-u16vector-set!
                        %srfi-160-u16vector->list %srfi-160-list->u16vector %srfi-160-u16vector-copy
                        %srfi-160-u16vector-copy! %srfi-160-u16vector-fill! %srfi-160-u16vector-append
                        %srfi-160-u16vector->vector %srfi-160-vector->u16vector %srfi-160-u16?)
                  (%srfi-160-make-u16vector make-%hvector)
                  (%srfi-160-u16vector %hvector)
                  (%srfi-160-u16vector? %hvector?)
                  (%srfi-160-u16vector-length %hvector-length)
                  (%srfi-160-u16vector-ref %hvector-ref)
                  (%srfi-160-u16vector-set! %hvector-set!)
                  (%srfi-160-u16vector->list %hvector->list)
                  (%srfi-160-list->u16vector list->%hvector)
                  (%srfi-160-u16vector-copy %hvector-copy)
                  (%srfi-160-u16vector-copy! %hvector-copy!)
                  (%srfi-160-u16vector-fill! %hvector-fill!)
                  (%srfi-160-u16vector-append %hvector-append)
                  (%srfi-160-u16vector->vector %hvector->vector)
                  (%srfi-160-vector->u16vector vector->%hvector)
                  (%srfi-160-u16? %h?)))
  ;; Constructors
  (export
   (rename make-%hvector make-u16vector)
   (rename %hvector u16vector)
   (rename %hvector-unfold u16vector-unfold)
   (rename %hvector-unfold-right u16vector-unfold-right)
   (rename %hvector-copy u16vector-copy)
   (rename %hvector-reverse-copy u16vector-reverse-copy)
   (rename %hvector-append u16vector-append)
   (rename %hvector-concatenate u16vector-concatenate)
   (rename %hvector-append-subvectors u16vector-append-subvectors))
  ;; Predicates
  (export
   (rename %h? u16?)
   (rename %hvector? u16vector?)
   (rename %hvector-empty? u16vector-empty?)
   (rename %hvector= u16vector=))
  ;; Selectors
  (export
   (rename %hvector-ref u16vector-ref)
   (rename %hvector-length u16vector-length))
  ;; Iteration
  (export
   (rename %hvector-take u16vector-take)
   (rename %hvector-take-right u16vector-take-right)
   (rename %hvector-drop u16vector-drop)
   (rename %hvector-drop-right u16vector-drop-right)
   (rename %hvector-segment u16vector-segment)
   (rename %hvector-fold u16vector-fold)
   (rename %hvector-fold-right u16vector-fold-right)
   (rename %hvector-map u16vector-map)
   (rename %hvector-map! u16vector-map!)
   (rename %hvector-for-each u16vector-for-each)
   (rename %hvector-count u16vector-count)
   (rename %hvector-cumulate u16vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while u16vector-take-while)
   (rename %hvector-take-while-right u16vector-take-while-right)
   (rename %hvector-drop-while u16vector-drop-while)
   (rename %hvector-drop-while-right u16vector-drop-while-right)
   (rename %hvector-index u16vector-index)
   (rename %hvector-index-right u16vector-index-right)
   (rename %hvector-skip u16vector-skip)
   (rename %hvector-skip-right u16vector-skip-right)
   (rename %hvector-any u16vector-any)
   (rename %hvector-every u16vector-every)
   (rename %hvector-partition u16vector-partition)
   (rename %hvector-filter u16vector-filter)
   (rename %hvector-remove u16vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! u16vector-set!)
   (rename %hvector-swap! u16vector-swap!)
   (rename %hvector-fill! u16vector-fill!)
   (rename %hvector-reverse! u16vector-reverse!)
   (rename %hvector-copy! u16vector-copy!)
   (rename %hvector-reverse-copy! u16vector-reverse-copy!)
   (rename %hvector-unfold! u16vector-unfold!)
   (rename %hvector-unfold-right! u16vector-unfold-right!))
  ;; Conversion
  (export
   (rename %hvector->list u16vector->list)
   (rename list->%hvector list->u16vector)
   (rename reverse-%hvector->list reverse-u16vector->list)
   (rename reverse-list->%hvector reverse-list->u16vector)
   (rename %hvector->vector u16vector->vector)
   (rename vector->%hvector vector->u16vector))
  ;; Misc
  (export
   (rename make-%hvector-generator make-u16vector-generator)
   (rename %hvector-comparator u16vector-comparator)
   (rename write-%hvector write-u16vector))
  (include "160/at-impl.scm"))
