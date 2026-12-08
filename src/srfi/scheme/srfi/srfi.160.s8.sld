;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 s8) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 s8)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-s8vector %srfi-160-s8vector %srfi-160-s8vector?
                        %srfi-160-s8vector-length %srfi-160-s8vector-ref %srfi-160-s8vector-set!
                        %srfi-160-s8vector->list %srfi-160-list->s8vector %srfi-160-s8vector-copy
                        %srfi-160-s8vector-copy! %srfi-160-s8vector-fill! %srfi-160-s8vector-append
                        %srfi-160-s8vector->vector %srfi-160-vector->s8vector %srfi-160-s8?)
                  (%srfi-160-make-s8vector make-s8vector)
                  (%srfi-160-s8vector s8vector)
                  (%srfi-160-s8vector? s8vector?)
                  (%srfi-160-s8vector-length s8vector-length)
                  (%srfi-160-s8vector-ref s8vector-ref)
                  (%srfi-160-s8vector-set! s8vector-set!)
                  (%srfi-160-s8vector->list s8vector->list)
                  (%srfi-160-list->s8vector list->s8vector)
                  (%srfi-160-s8vector-copy s8vector-copy)
                  (%srfi-160-s8vector-copy! s8vector-copy!)
                  (%srfi-160-s8vector-fill! s8vector-fill!)
                  (%srfi-160-s8vector-append s8vector-append)
                  (%srfi-160-s8vector->vector s8vector->vector)
                  (%srfi-160-vector->s8vector vector->s8vector)
                  (%srfi-160-s8? s8?)))
  ;; Constructors
  (export
   make-s8vector
   s8vector
   (rename %hvector-unfold s8vector-unfold)
   (rename %hvector-unfold-right s8vector-unfold-right)
   s8vector-copy
   (rename %hvector-reverse-copy s8vector-reverse-copy)
   s8vector-append
   (rename %hvector-concatenate s8vector-concatenate)
   (rename %hvector-append-subvectors s8vector-append-subvectors))
  ;; Predicates
  (export
   s8?
   s8vector?
   (rename %hvector-empty? s8vector-empty?)
   (rename %hvector= s8vector=))
  ;; Selectors
  (export
   s8vector-ref
   s8vector-length)
  ;; Iteration
  (export
   (rename %hvector-take s8vector-take)
   (rename %hvector-take-right s8vector-take-right)
   (rename %hvector-drop s8vector-drop)
   (rename %hvector-drop-right s8vector-drop-right)
   (rename %hvector-segment s8vector-segment)
   (rename %hvector-fold s8vector-fold)
   (rename %hvector-fold-right s8vector-fold-right)
   (rename %hvector-map s8vector-map)
   (rename %hvector-map! s8vector-map!)
   (rename %hvector-for-each s8vector-for-each)
   (rename %hvector-count s8vector-count)
   (rename %hvector-cumulate s8vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while s8vector-take-while)
   (rename %hvector-take-while-right s8vector-take-while-right)
   (rename %hvector-drop-while s8vector-drop-while)
   (rename %hvector-drop-while-right s8vector-drop-while-right)
   (rename %hvector-index s8vector-index)
   (rename %hvector-index-right s8vector-index-right)
   (rename %hvector-skip s8vector-skip)
   (rename %hvector-skip-right s8vector-skip-right)
   (rename %hvector-any s8vector-any)
   (rename %hvector-every s8vector-every)
   (rename %hvector-partition s8vector-partition)
   (rename %hvector-filter s8vector-filter)
   (rename %hvector-remove s8vector-remove))
  ;; Mutators
  (export
   s8vector-set!
   (rename %hvector-swap! s8vector-swap!)
   s8vector-fill!
   (rename %hvector-reverse! s8vector-reverse!)
   s8vector-copy!
   (rename %hvector-reverse-copy! s8vector-reverse-copy!)
   (rename %hvector-unfold! s8vector-unfold!)
   (rename %hvector-unfold-right! s8vector-unfold-right!))
  ;; Conversion
  (export
   s8vector->list
   list->s8vector
   (rename reverse-%hvector->list reverse-s8vector->list)
   (rename reverse-list->%hvector reverse-list->s8vector)
   s8vector->vector
   vector->s8vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-s8vector-generator)
   (rename %hvector-comparator s8vector-comparator)
   (rename write-%hvector write-s8vector))
  (begin
    (define make-%hvector make-s8vector)
    (define %hvector s8vector)
    (define %hvector? s8vector?)
    (define %hvector-length s8vector-length)
    (define %hvector-ref s8vector-ref)
    (define %hvector-set! s8vector-set!)
    (define %hvector->list s8vector->list)
    (define list->%hvector list->s8vector)
    (define %hvector-copy s8vector-copy)
    (define %hvector-copy! s8vector-copy!)
    (define %hvector-fill! s8vector-fill!)
    (define %hvector-append s8vector-append)
    (define %hvector->vector s8vector->vector)
    (define vector->%hvector vector->s8vector)
    (define %h? s8?))
  (include "160/at-impl.scm"))
