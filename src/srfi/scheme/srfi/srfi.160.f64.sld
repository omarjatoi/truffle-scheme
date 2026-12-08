;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 f64) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 f64)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-f64vector %srfi-160-f64vector %srfi-160-f64vector?
                        %srfi-160-f64vector-length %srfi-160-f64vector-ref %srfi-160-f64vector-set!
                        %srfi-160-f64vector->list %srfi-160-list->f64vector %srfi-160-f64vector-copy
                        %srfi-160-f64vector-copy! %srfi-160-f64vector-fill! %srfi-160-f64vector-append
                        %srfi-160-f64vector->vector %srfi-160-vector->f64vector %srfi-160-f64?)
                  (%srfi-160-make-f64vector make-f64vector)
                  (%srfi-160-f64vector f64vector)
                  (%srfi-160-f64vector? f64vector?)
                  (%srfi-160-f64vector-length f64vector-length)
                  (%srfi-160-f64vector-ref f64vector-ref)
                  (%srfi-160-f64vector-set! f64vector-set!)
                  (%srfi-160-f64vector->list f64vector->list)
                  (%srfi-160-list->f64vector list->f64vector)
                  (%srfi-160-f64vector-copy f64vector-copy)
                  (%srfi-160-f64vector-copy! f64vector-copy!)
                  (%srfi-160-f64vector-fill! f64vector-fill!)
                  (%srfi-160-f64vector-append f64vector-append)
                  (%srfi-160-f64vector->vector f64vector->vector)
                  (%srfi-160-vector->f64vector vector->f64vector)
                  (%srfi-160-f64? f64?)))
  ;; Constructors
  (export
   make-f64vector
   f64vector
   (rename %hvector-unfold f64vector-unfold)
   (rename %hvector-unfold-right f64vector-unfold-right)
   f64vector-copy
   (rename %hvector-reverse-copy f64vector-reverse-copy)
   f64vector-append
   (rename %hvector-concatenate f64vector-concatenate)
   (rename %hvector-append-subvectors f64vector-append-subvectors))
  ;; Predicates
  (export
   f64?
   f64vector?
   (rename %hvector-empty? f64vector-empty?)
   (rename %hvector= f64vector=))
  ;; Selectors
  (export
   f64vector-ref
   f64vector-length)
  ;; Iteration
  (export
   (rename %hvector-take f64vector-take)
   (rename %hvector-take-right f64vector-take-right)
   (rename %hvector-drop f64vector-drop)
   (rename %hvector-drop-right f64vector-drop-right)
   (rename %hvector-segment f64vector-segment)
   (rename %hvector-fold f64vector-fold)
   (rename %hvector-fold-right f64vector-fold-right)
   (rename %hvector-map f64vector-map)
   (rename %hvector-map! f64vector-map!)
   (rename %hvector-for-each f64vector-for-each)
   (rename %hvector-count f64vector-count)
   (rename %hvector-cumulate f64vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while f64vector-take-while)
   (rename %hvector-take-while-right f64vector-take-while-right)
   (rename %hvector-drop-while f64vector-drop-while)
   (rename %hvector-drop-while-right f64vector-drop-while-right)
   (rename %hvector-index f64vector-index)
   (rename %hvector-index-right f64vector-index-right)
   (rename %hvector-skip f64vector-skip)
   (rename %hvector-skip-right f64vector-skip-right)
   (rename %hvector-any f64vector-any)
   (rename %hvector-every f64vector-every)
   (rename %hvector-partition f64vector-partition)
   (rename %hvector-filter f64vector-filter)
   (rename %hvector-remove f64vector-remove))
  ;; Mutators
  (export
   f64vector-set!
   (rename %hvector-swap! f64vector-swap!)
   f64vector-fill!
   (rename %hvector-reverse! f64vector-reverse!)
   f64vector-copy!
   (rename %hvector-reverse-copy! f64vector-reverse-copy!)
   (rename %hvector-unfold! f64vector-unfold!)
   (rename %hvector-unfold-right! f64vector-unfold-right!))
  ;; Conversion
  (export
   f64vector->list
   list->f64vector
   (rename reverse-%hvector->list reverse-f64vector->list)
   (rename reverse-list->%hvector reverse-list->f64vector)
   f64vector->vector
   vector->f64vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-f64vector-generator)
   (rename %hvector-comparator f64vector-comparator)
   (rename write-%hvector write-f64vector))
  (begin
    (define make-%hvector make-f64vector)
    (define %hvector f64vector)
    (define %hvector? f64vector?)
    (define %hvector-length f64vector-length)
    (define %hvector-ref f64vector-ref)
    (define %hvector-set! f64vector-set!)
    (define %hvector->list f64vector->list)
    (define list->%hvector list->f64vector)
    (define %hvector-copy f64vector-copy)
    (define %hvector-copy! f64vector-copy!)
    (define %hvector-fill! f64vector-fill!)
    (define %hvector-append f64vector-append)
    (define %hvector->vector f64vector->vector)
    (define vector->%hvector vector->f64vector)
    (define %h? f64?))
  (include "160/at-impl.scm"))
