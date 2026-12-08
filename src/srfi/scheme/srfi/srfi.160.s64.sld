;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 s64) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 s64)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-s64vector %srfi-160-s64vector %srfi-160-s64vector?
                        %srfi-160-s64vector-length %srfi-160-s64vector-ref %srfi-160-s64vector-set!
                        %srfi-160-s64vector->list %srfi-160-list->s64vector %srfi-160-s64vector-copy
                        %srfi-160-s64vector-copy! %srfi-160-s64vector-fill! %srfi-160-s64vector-append
                        %srfi-160-s64vector->vector %srfi-160-vector->s64vector %srfi-160-s64?)
                  (%srfi-160-make-s64vector make-s64vector)
                  (%srfi-160-s64vector s64vector)
                  (%srfi-160-s64vector? s64vector?)
                  (%srfi-160-s64vector-length s64vector-length)
                  (%srfi-160-s64vector-ref s64vector-ref)
                  (%srfi-160-s64vector-set! s64vector-set!)
                  (%srfi-160-s64vector->list s64vector->list)
                  (%srfi-160-list->s64vector list->s64vector)
                  (%srfi-160-s64vector-copy s64vector-copy)
                  (%srfi-160-s64vector-copy! s64vector-copy!)
                  (%srfi-160-s64vector-fill! s64vector-fill!)
                  (%srfi-160-s64vector-append s64vector-append)
                  (%srfi-160-s64vector->vector s64vector->vector)
                  (%srfi-160-vector->s64vector vector->s64vector)
                  (%srfi-160-s64? s64?)))
  ;; Constructors
  (export
   make-s64vector
   s64vector
   (rename %hvector-unfold s64vector-unfold)
   (rename %hvector-unfold-right s64vector-unfold-right)
   s64vector-copy
   (rename %hvector-reverse-copy s64vector-reverse-copy)
   s64vector-append
   (rename %hvector-concatenate s64vector-concatenate)
   (rename %hvector-append-subvectors s64vector-append-subvectors))
  ;; Predicates
  (export
   s64?
   s64vector?
   (rename %hvector-empty? s64vector-empty?)
   (rename %hvector= s64vector=))
  ;; Selectors
  (export
   s64vector-ref
   s64vector-length)
  ;; Iteration
  (export
   (rename %hvector-take s64vector-take)
   (rename %hvector-take-right s64vector-take-right)
   (rename %hvector-drop s64vector-drop)
   (rename %hvector-drop-right s64vector-drop-right)
   (rename %hvector-segment s64vector-segment)
   (rename %hvector-fold s64vector-fold)
   (rename %hvector-fold-right s64vector-fold-right)
   (rename %hvector-map s64vector-map)
   (rename %hvector-map! s64vector-map!)
   (rename %hvector-for-each s64vector-for-each)
   (rename %hvector-count s64vector-count)
   (rename %hvector-cumulate s64vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while s64vector-take-while)
   (rename %hvector-take-while-right s64vector-take-while-right)
   (rename %hvector-drop-while s64vector-drop-while)
   (rename %hvector-drop-while-right s64vector-drop-while-right)
   (rename %hvector-index s64vector-index)
   (rename %hvector-index-right s64vector-index-right)
   (rename %hvector-skip s64vector-skip)
   (rename %hvector-skip-right s64vector-skip-right)
   (rename %hvector-any s64vector-any)
   (rename %hvector-every s64vector-every)
   (rename %hvector-partition s64vector-partition)
   (rename %hvector-filter s64vector-filter)
   (rename %hvector-remove s64vector-remove))
  ;; Mutators
  (export
   s64vector-set!
   (rename %hvector-swap! s64vector-swap!)
   s64vector-fill!
   (rename %hvector-reverse! s64vector-reverse!)
   s64vector-copy!
   (rename %hvector-reverse-copy! s64vector-reverse-copy!)
   (rename %hvector-unfold! s64vector-unfold!)
   (rename %hvector-unfold-right! s64vector-unfold-right!))
  ;; Conversion
  (export
   s64vector->list
   list->s64vector
   (rename reverse-%hvector->list reverse-s64vector->list)
   (rename reverse-list->%hvector reverse-list->s64vector)
   s64vector->vector
   vector->s64vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-s64vector-generator)
   (rename %hvector-comparator s64vector-comparator)
   (rename write-%hvector write-s64vector))
  (begin
    (define make-%hvector make-s64vector)
    (define %hvector s64vector)
    (define %hvector? s64vector?)
    (define %hvector-length s64vector-length)
    (define %hvector-ref s64vector-ref)
    (define %hvector-set! s64vector-set!)
    (define %hvector->list s64vector->list)
    (define list->%hvector list->s64vector)
    (define %hvector-copy s64vector-copy)
    (define %hvector-copy! s64vector-copy!)
    (define %hvector-fill! s64vector-fill!)
    (define %hvector-append s64vector-append)
    (define %hvector->vector s64vector->vector)
    (define vector->%hvector vector->s64vector)
    (define %h? s64?))
  (include "160/at-impl.scm"))
