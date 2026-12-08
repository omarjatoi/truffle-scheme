;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 u64) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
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
                  (%srfi-160-make-u64vector make-u64vector)
                  (%srfi-160-u64vector u64vector)
                  (%srfi-160-u64vector? u64vector?)
                  (%srfi-160-u64vector-length u64vector-length)
                  (%srfi-160-u64vector-ref u64vector-ref)
                  (%srfi-160-u64vector-set! u64vector-set!)
                  (%srfi-160-u64vector->list u64vector->list)
                  (%srfi-160-list->u64vector list->u64vector)
                  (%srfi-160-u64vector-copy u64vector-copy)
                  (%srfi-160-u64vector-copy! u64vector-copy!)
                  (%srfi-160-u64vector-fill! u64vector-fill!)
                  (%srfi-160-u64vector-append u64vector-append)
                  (%srfi-160-u64vector->vector u64vector->vector)
                  (%srfi-160-vector->u64vector vector->u64vector)
                  (%srfi-160-u64? u64?)))
  ;; Constructors
  (export
   make-u64vector
   u64vector
   (rename %hvector-unfold u64vector-unfold)
   (rename %hvector-unfold-right u64vector-unfold-right)
   u64vector-copy
   (rename %hvector-reverse-copy u64vector-reverse-copy)
   u64vector-append
   (rename %hvector-concatenate u64vector-concatenate)
   (rename %hvector-append-subvectors u64vector-append-subvectors))
  ;; Predicates
  (export
   u64?
   u64vector?
   (rename %hvector-empty? u64vector-empty?)
   (rename %hvector= u64vector=))
  ;; Selectors
  (export
   u64vector-ref
   u64vector-length)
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
   u64vector-set!
   (rename %hvector-swap! u64vector-swap!)
   u64vector-fill!
   (rename %hvector-reverse! u64vector-reverse!)
   u64vector-copy!
   (rename %hvector-reverse-copy! u64vector-reverse-copy!)
   (rename %hvector-unfold! u64vector-unfold!)
   (rename %hvector-unfold-right! u64vector-unfold-right!))
  ;; Conversion
  (export
   u64vector->list
   list->u64vector
   (rename reverse-%hvector->list reverse-u64vector->list)
   (rename reverse-list->%hvector reverse-list->u64vector)
   u64vector->vector
   vector->u64vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-u64vector-generator)
   (rename %hvector-comparator u64vector-comparator)
   (rename write-%hvector write-u64vector))
  (begin
    (define make-%hvector make-u64vector)
    (define %hvector u64vector)
    (define %hvector? u64vector?)
    (define %hvector-length u64vector-length)
    (define %hvector-ref u64vector-ref)
    (define %hvector-set! u64vector-set!)
    (define %hvector->list u64vector->list)
    (define list->%hvector list->u64vector)
    (define %hvector-copy u64vector-copy)
    (define %hvector-copy! u64vector-copy!)
    (define %hvector-fill! u64vector-fill!)
    (define %hvector-append u64vector-append)
    (define %hvector->vector u64vector->vector)
    (define vector->%hvector vector->u64vector)
    (define %h? u64?))
  (include "160/at-impl.scm"))
