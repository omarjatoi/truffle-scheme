;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 s32) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 s32)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-s32vector %srfi-160-s32vector %srfi-160-s32vector?
                        %srfi-160-s32vector-length %srfi-160-s32vector-ref %srfi-160-s32vector-set!
                        %srfi-160-s32vector->list %srfi-160-list->s32vector %srfi-160-s32vector-copy
                        %srfi-160-s32vector-copy! %srfi-160-s32vector-fill! %srfi-160-s32vector-append
                        %srfi-160-s32vector->vector %srfi-160-vector->s32vector %srfi-160-s32?)
                  (%srfi-160-make-s32vector make-s32vector)
                  (%srfi-160-s32vector s32vector)
                  (%srfi-160-s32vector? s32vector?)
                  (%srfi-160-s32vector-length s32vector-length)
                  (%srfi-160-s32vector-ref s32vector-ref)
                  (%srfi-160-s32vector-set! s32vector-set!)
                  (%srfi-160-s32vector->list s32vector->list)
                  (%srfi-160-list->s32vector list->s32vector)
                  (%srfi-160-s32vector-copy s32vector-copy)
                  (%srfi-160-s32vector-copy! s32vector-copy!)
                  (%srfi-160-s32vector-fill! s32vector-fill!)
                  (%srfi-160-s32vector-append s32vector-append)
                  (%srfi-160-s32vector->vector s32vector->vector)
                  (%srfi-160-vector->s32vector vector->s32vector)
                  (%srfi-160-s32? s32?)))
  ;; Constructors
  (export
   make-s32vector
   s32vector
   (rename %hvector-unfold s32vector-unfold)
   (rename %hvector-unfold-right s32vector-unfold-right)
   s32vector-copy
   (rename %hvector-reverse-copy s32vector-reverse-copy)
   s32vector-append
   (rename %hvector-concatenate s32vector-concatenate)
   (rename %hvector-append-subvectors s32vector-append-subvectors))
  ;; Predicates
  (export
   s32?
   s32vector?
   (rename %hvector-empty? s32vector-empty?)
   (rename %hvector= s32vector=))
  ;; Selectors
  (export
   s32vector-ref
   s32vector-length)
  ;; Iteration
  (export
   (rename %hvector-take s32vector-take)
   (rename %hvector-take-right s32vector-take-right)
   (rename %hvector-drop s32vector-drop)
   (rename %hvector-drop-right s32vector-drop-right)
   (rename %hvector-segment s32vector-segment)
   (rename %hvector-fold s32vector-fold)
   (rename %hvector-fold-right s32vector-fold-right)
   (rename %hvector-map s32vector-map)
   (rename %hvector-map! s32vector-map!)
   (rename %hvector-for-each s32vector-for-each)
   (rename %hvector-count s32vector-count)
   (rename %hvector-cumulate s32vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while s32vector-take-while)
   (rename %hvector-take-while-right s32vector-take-while-right)
   (rename %hvector-drop-while s32vector-drop-while)
   (rename %hvector-drop-while-right s32vector-drop-while-right)
   (rename %hvector-index s32vector-index)
   (rename %hvector-index-right s32vector-index-right)
   (rename %hvector-skip s32vector-skip)
   (rename %hvector-skip-right s32vector-skip-right)
   (rename %hvector-any s32vector-any)
   (rename %hvector-every s32vector-every)
   (rename %hvector-partition s32vector-partition)
   (rename %hvector-filter s32vector-filter)
   (rename %hvector-remove s32vector-remove))
  ;; Mutators
  (export
   s32vector-set!
   (rename %hvector-swap! s32vector-swap!)
   s32vector-fill!
   (rename %hvector-reverse! s32vector-reverse!)
   s32vector-copy!
   (rename %hvector-reverse-copy! s32vector-reverse-copy!)
   (rename %hvector-unfold! s32vector-unfold!)
   (rename %hvector-unfold-right! s32vector-unfold-right!))
  ;; Conversion
  (export
   s32vector->list
   list->s32vector
   (rename reverse-%hvector->list reverse-s32vector->list)
   (rename reverse-list->%hvector reverse-list->s32vector)
   s32vector->vector
   vector->s32vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-s32vector-generator)
   (rename %hvector-comparator s32vector-comparator)
   (rename write-%hvector write-s32vector))
  (begin
    (define make-%hvector make-s32vector)
    (define %hvector s32vector)
    (define %hvector? s32vector?)
    (define %hvector-length s32vector-length)
    (define %hvector-ref s32vector-ref)
    (define %hvector-set! s32vector-set!)
    (define %hvector->list s32vector->list)
    (define list->%hvector list->s32vector)
    (define %hvector-copy s32vector-copy)
    (define %hvector-copy! s32vector-copy!)
    (define %hvector-fill! s32vector-fill!)
    (define %hvector-append s32vector-append)
    (define %hvector->vector s32vector->vector)
    (define vector->%hvector vector->s32vector)
    (define %h? s32?))
  (include "160/at-impl.scm"))
