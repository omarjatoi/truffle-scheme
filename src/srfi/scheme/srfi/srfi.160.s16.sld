;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 s16) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22f63c1, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, renamed on
;; import to the %hvector names it uses and on export to the type's.
(define-library (srfi 160 s16)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-s16vector %srfi-160-s16vector %srfi-160-s16vector?
                        %srfi-160-s16vector-length %srfi-160-s16vector-ref %srfi-160-s16vector-set!
                        %srfi-160-s16vector->list %srfi-160-list->s16vector %srfi-160-s16vector-copy
                        %srfi-160-s16vector-copy! %srfi-160-s16vector-fill! %srfi-160-s16vector-append
                        %srfi-160-s16vector->vector %srfi-160-vector->s16vector %srfi-160-s16?)
                  (%srfi-160-make-s16vector make-%hvector)
                  (%srfi-160-s16vector %hvector)
                  (%srfi-160-s16vector? %hvector?)
                  (%srfi-160-s16vector-length %hvector-length)
                  (%srfi-160-s16vector-ref %hvector-ref)
                  (%srfi-160-s16vector-set! %hvector-set!)
                  (%srfi-160-s16vector->list %hvector->list)
                  (%srfi-160-list->s16vector list->%hvector)
                  (%srfi-160-s16vector-copy %hvector-copy)
                  (%srfi-160-s16vector-copy! %hvector-copy!)
                  (%srfi-160-s16vector-fill! %hvector-fill!)
                  (%srfi-160-s16vector-append %hvector-append)
                  (%srfi-160-s16vector->vector %hvector->vector)
                  (%srfi-160-vector->s16vector vector->%hvector)
                  (%srfi-160-s16? %h?)))
  ;; Constructors
  (export
   (rename make-%hvector make-s16vector)
   (rename %hvector s16vector)
   (rename %hvector-unfold s16vector-unfold)
   (rename %hvector-unfold-right s16vector-unfold-right)
   (rename %hvector-copy s16vector-copy)
   (rename %hvector-reverse-copy s16vector-reverse-copy)
   (rename %hvector-append s16vector-append)
   (rename %hvector-concatenate s16vector-concatenate)
   (rename %hvector-append-subvectors s16vector-append-subvectors))
  ;; Predicates
  (export
   (rename %h? s16?)
   (rename %hvector? s16vector?)
   (rename %hvector-empty? s16vector-empty?)
   (rename %hvector= s16vector=))
  ;; Selectors
  (export
   (rename %hvector-ref s16vector-ref)
   (rename %hvector-length s16vector-length))
  ;; Iteration
  (export
   (rename %hvector-take s16vector-take)
   (rename %hvector-take-right s16vector-take-right)
   (rename %hvector-drop s16vector-drop)
   (rename %hvector-drop-right s16vector-drop-right)
   (rename %hvector-segment s16vector-segment)
   (rename %hvector-fold s16vector-fold)
   (rename %hvector-fold-right s16vector-fold-right)
   (rename %hvector-map s16vector-map)
   (rename %hvector-map! s16vector-map!)
   (rename %hvector-for-each s16vector-for-each)
   (rename %hvector-count s16vector-count)
   (rename %hvector-cumulate s16vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while s16vector-take-while)
   (rename %hvector-take-while-right s16vector-take-while-right)
   (rename %hvector-drop-while s16vector-drop-while)
   (rename %hvector-drop-while-right s16vector-drop-while-right)
   (rename %hvector-index s16vector-index)
   (rename %hvector-index-right s16vector-index-right)
   (rename %hvector-skip s16vector-skip)
   (rename %hvector-skip-right s16vector-skip-right)
   (rename %hvector-any s16vector-any)
   (rename %hvector-every s16vector-every)
   (rename %hvector-partition s16vector-partition)
   (rename %hvector-filter s16vector-filter)
   (rename %hvector-remove s16vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! s16vector-set!)
   (rename %hvector-swap! s16vector-swap!)
   (rename %hvector-fill! s16vector-fill!)
   (rename %hvector-reverse! s16vector-reverse!)
   (rename %hvector-copy! s16vector-copy!)
   (rename %hvector-reverse-copy! s16vector-reverse-copy!)
   (rename %hvector-unfold! s16vector-unfold!)
   (rename %hvector-unfold-right! s16vector-unfold-right!))
  ;; Conversion
  (export
   (rename %hvector->list s16vector->list)
   (rename list->%hvector list->s16vector)
   (rename reverse-%hvector->list reverse-s16vector->list)
   (rename reverse-list->%hvector reverse-list->s16vector)
   (rename %hvector->vector s16vector->vector)
   (rename vector->%hvector vector->s16vector))
  ;; Misc
  (export
   (rename make-%hvector-generator make-s16vector-generator)
   (rename %hvector-comparator s16vector-comparator)
   (rename write-%hvector write-s16vector))
  (include "160/at-impl.scm"))
