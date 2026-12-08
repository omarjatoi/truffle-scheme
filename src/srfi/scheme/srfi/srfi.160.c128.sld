;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 c128) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, renamed on
;; import to the %hvector names it uses and on export to the type's.
(define-library (srfi 160 c128)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-c128vector %srfi-160-c128vector %srfi-160-c128vector?
                        %srfi-160-c128vector-length %srfi-160-c128vector-ref %srfi-160-c128vector-set!
                        %srfi-160-c128vector->list %srfi-160-list->c128vector %srfi-160-c128vector-copy
                        %srfi-160-c128vector-copy! %srfi-160-c128vector-fill! %srfi-160-c128vector-append
                        %srfi-160-c128vector->vector %srfi-160-vector->c128vector %srfi-160-c128?)
                  (%srfi-160-make-c128vector make-%hvector)
                  (%srfi-160-c128vector %hvector)
                  (%srfi-160-c128vector? %hvector?)
                  (%srfi-160-c128vector-length %hvector-length)
                  (%srfi-160-c128vector-ref %hvector-ref)
                  (%srfi-160-c128vector-set! %hvector-set!)
                  (%srfi-160-c128vector->list %hvector->list)
                  (%srfi-160-list->c128vector list->%hvector)
                  (%srfi-160-c128vector-copy %hvector-copy)
                  (%srfi-160-c128vector-copy! %hvector-copy!)
                  (%srfi-160-c128vector-fill! %hvector-fill!)
                  (%srfi-160-c128vector-append %hvector-append)
                  (%srfi-160-c128vector->vector %hvector->vector)
                  (%srfi-160-vector->c128vector vector->%hvector)
                  (%srfi-160-c128? %h?)))
  ;; Constructors
  (export
   (rename make-%hvector make-c128vector)
   (rename %hvector c128vector)
   (rename %hvector-unfold c128vector-unfold)
   (rename %hvector-unfold-right c128vector-unfold-right)
   (rename %hvector-copy c128vector-copy)
   (rename %hvector-reverse-copy c128vector-reverse-copy)
   (rename %hvector-append c128vector-append)
   (rename %hvector-concatenate c128vector-concatenate)
   (rename %hvector-append-subvectors c128vector-append-subvectors))
  ;; Predicates
  (export
   (rename %h? c128?)
   (rename %hvector? c128vector?)
   (rename %hvector-empty? c128vector-empty?)
   (rename %hvector= c128vector=))
  ;; Selectors
  (export
   (rename %hvector-ref c128vector-ref)
   (rename %hvector-length c128vector-length))
  ;; Iteration
  (export
   (rename %hvector-take c128vector-take)
   (rename %hvector-take-right c128vector-take-right)
   (rename %hvector-drop c128vector-drop)
   (rename %hvector-drop-right c128vector-drop-right)
   (rename %hvector-segment c128vector-segment)
   (rename %hvector-fold c128vector-fold)
   (rename %hvector-fold-right c128vector-fold-right)
   (rename %hvector-map c128vector-map)
   (rename %hvector-map! c128vector-map!)
   (rename %hvector-for-each c128vector-for-each)
   (rename %hvector-count c128vector-count)
   (rename %hvector-cumulate c128vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while c128vector-take-while)
   (rename %hvector-take-while-right c128vector-take-while-right)
   (rename %hvector-drop-while c128vector-drop-while)
   (rename %hvector-drop-while-right c128vector-drop-while-right)
   (rename %hvector-index c128vector-index)
   (rename %hvector-index-right c128vector-index-right)
   (rename %hvector-skip c128vector-skip)
   (rename %hvector-skip-right c128vector-skip-right)
   (rename %hvector-any c128vector-any)
   (rename %hvector-every c128vector-every)
   (rename %hvector-partition c128vector-partition)
   (rename %hvector-filter c128vector-filter)
   (rename %hvector-remove c128vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! c128vector-set!)
   (rename %hvector-swap! c128vector-swap!)
   (rename %hvector-fill! c128vector-fill!)
   (rename %hvector-reverse! c128vector-reverse!)
   (rename %hvector-copy! c128vector-copy!)
   (rename %hvector-reverse-copy! c128vector-reverse-copy!)
   (rename %hvector-unfold! c128vector-unfold!)
   (rename %hvector-unfold-right! c128vector-unfold-right!))
  ;; Conversion
  (export
   (rename %hvector->list c128vector->list)
   (rename list->%hvector list->c128vector)
   (rename reverse-%hvector->list reverse-c128vector->list)
   (rename reverse-list->%hvector reverse-list->c128vector)
   (rename %hvector->vector c128vector->vector)
   (rename vector->%hvector vector->c128vector))
  ;; Misc
  (export
   (rename make-%hvector-generator make-c128vector-generator)
   (rename %hvector-comparator c128vector-comparator)
   (rename write-%hvector write-c128vector))
  (include "160/at-impl.scm"))
