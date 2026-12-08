;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 f32) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 f32)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-f32vector %srfi-160-f32vector %srfi-160-f32vector?
                        %srfi-160-f32vector-length %srfi-160-f32vector-ref %srfi-160-f32vector-set!
                        %srfi-160-f32vector->list %srfi-160-list->f32vector %srfi-160-f32vector-copy
                        %srfi-160-f32vector-copy! %srfi-160-f32vector-fill! %srfi-160-f32vector-append
                        %srfi-160-f32vector->vector %srfi-160-vector->f32vector %srfi-160-f32?)
                  (%srfi-160-make-f32vector make-f32vector)
                  (%srfi-160-f32vector f32vector)
                  (%srfi-160-f32vector? f32vector?)
                  (%srfi-160-f32vector-length f32vector-length)
                  (%srfi-160-f32vector-ref f32vector-ref)
                  (%srfi-160-f32vector-set! f32vector-set!)
                  (%srfi-160-f32vector->list f32vector->list)
                  (%srfi-160-list->f32vector list->f32vector)
                  (%srfi-160-f32vector-copy f32vector-copy)
                  (%srfi-160-f32vector-copy! f32vector-copy!)
                  (%srfi-160-f32vector-fill! f32vector-fill!)
                  (%srfi-160-f32vector-append f32vector-append)
                  (%srfi-160-f32vector->vector f32vector->vector)
                  (%srfi-160-vector->f32vector vector->f32vector)
                  (%srfi-160-f32? f32?)))
  ;; Constructors
  (export
   make-f32vector
   f32vector
   (rename %hvector-unfold f32vector-unfold)
   (rename %hvector-unfold-right f32vector-unfold-right)
   f32vector-copy
   (rename %hvector-reverse-copy f32vector-reverse-copy)
   f32vector-append
   (rename %hvector-concatenate f32vector-concatenate)
   (rename %hvector-append-subvectors f32vector-append-subvectors))
  ;; Predicates
  (export
   f32?
   f32vector?
   (rename %hvector-empty? f32vector-empty?)
   (rename %hvector= f32vector=))
  ;; Selectors
  (export
   f32vector-ref
   f32vector-length)
  ;; Iteration
  (export
   (rename %hvector-take f32vector-take)
   (rename %hvector-take-right f32vector-take-right)
   (rename %hvector-drop f32vector-drop)
   (rename %hvector-drop-right f32vector-drop-right)
   (rename %hvector-segment f32vector-segment)
   (rename %hvector-fold f32vector-fold)
   (rename %hvector-fold-right f32vector-fold-right)
   (rename %hvector-map f32vector-map)
   (rename %hvector-map! f32vector-map!)
   (rename %hvector-for-each f32vector-for-each)
   (rename %hvector-count f32vector-count)
   (rename %hvector-cumulate f32vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while f32vector-take-while)
   (rename %hvector-take-while-right f32vector-take-while-right)
   (rename %hvector-drop-while f32vector-drop-while)
   (rename %hvector-drop-while-right f32vector-drop-while-right)
   (rename %hvector-index f32vector-index)
   (rename %hvector-index-right f32vector-index-right)
   (rename %hvector-skip f32vector-skip)
   (rename %hvector-skip-right f32vector-skip-right)
   (rename %hvector-any f32vector-any)
   (rename %hvector-every f32vector-every)
   (rename %hvector-partition f32vector-partition)
   (rename %hvector-filter f32vector-filter)
   (rename %hvector-remove f32vector-remove))
  ;; Mutators
  (export
   f32vector-set!
   (rename %hvector-swap! f32vector-swap!)
   f32vector-fill!
   (rename %hvector-reverse! f32vector-reverse!)
   f32vector-copy!
   (rename %hvector-reverse-copy! f32vector-reverse-copy!)
   (rename %hvector-unfold! f32vector-unfold!)
   (rename %hvector-unfold-right! f32vector-unfold-right!))
  ;; Conversion
  (export
   f32vector->list
   list->f32vector
   (rename reverse-%hvector->list reverse-f32vector->list)
   (rename reverse-list->%hvector reverse-list->f32vector)
   f32vector->vector
   vector->f32vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-f32vector-generator)
   (rename %hvector-comparator f32vector-comparator)
   (rename write-%hvector write-f32vector))
  (begin
    (define make-%hvector make-f32vector)
    (define %hvector f32vector)
    (define %hvector? f32vector?)
    (define %hvector-length f32vector-length)
    (define %hvector-ref f32vector-ref)
    (define %hvector-set! f32vector-set!)
    (define %hvector->list f32vector->list)
    (define list->%hvector list->f32vector)
    (define %hvector-copy f32vector-copy)
    (define %hvector-copy! f32vector-copy!)
    (define %hvector-fill! f32vector-fill!)
    (define %hvector-append f32vector-append)
    (define %hvector->vector f32vector->vector)
    (define vector->%hvector vector->f32vector)
    (define %h? f32?))
  (include "160/at-impl.scm"))
