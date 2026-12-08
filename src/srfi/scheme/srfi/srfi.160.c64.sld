;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 c64) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 c64)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (r7rs %primitives)
                        %srfi-160-make-c64vector %srfi-160-c64vector %srfi-160-c64vector?
                        %srfi-160-c64vector-length %srfi-160-c64vector-ref %srfi-160-c64vector-set!
                        %srfi-160-c64vector->list %srfi-160-list->c64vector %srfi-160-c64vector-copy
                        %srfi-160-c64vector-copy! %srfi-160-c64vector-fill! %srfi-160-c64vector-append
                        %srfi-160-c64vector->vector %srfi-160-vector->c64vector %srfi-160-c64?)
                  (%srfi-160-make-c64vector make-c64vector)
                  (%srfi-160-c64vector c64vector)
                  (%srfi-160-c64vector? c64vector?)
                  (%srfi-160-c64vector-length c64vector-length)
                  (%srfi-160-c64vector-ref c64vector-ref)
                  (%srfi-160-c64vector-set! c64vector-set!)
                  (%srfi-160-c64vector->list c64vector->list)
                  (%srfi-160-list->c64vector list->c64vector)
                  (%srfi-160-c64vector-copy c64vector-copy)
                  (%srfi-160-c64vector-copy! c64vector-copy!)
                  (%srfi-160-c64vector-fill! c64vector-fill!)
                  (%srfi-160-c64vector-append c64vector-append)
                  (%srfi-160-c64vector->vector c64vector->vector)
                  (%srfi-160-vector->c64vector vector->c64vector)
                  (%srfi-160-c64? c64?)))
  ;; Constructors
  (export
   make-c64vector
   c64vector
   (rename %hvector-unfold c64vector-unfold)
   (rename %hvector-unfold-right c64vector-unfold-right)
   c64vector-copy
   (rename %hvector-reverse-copy c64vector-reverse-copy)
   c64vector-append
   (rename %hvector-concatenate c64vector-concatenate)
   (rename %hvector-append-subvectors c64vector-append-subvectors))
  ;; Predicates
  (export
   c64?
   c64vector?
   (rename %hvector-empty? c64vector-empty?)
   (rename %hvector= c64vector=))
  ;; Selectors
  (export
   c64vector-ref
   c64vector-length)
  ;; Iteration
  (export
   (rename %hvector-take c64vector-take)
   (rename %hvector-take-right c64vector-take-right)
   (rename %hvector-drop c64vector-drop)
   (rename %hvector-drop-right c64vector-drop-right)
   (rename %hvector-segment c64vector-segment)
   (rename %hvector-fold c64vector-fold)
   (rename %hvector-fold-right c64vector-fold-right)
   (rename %hvector-map c64vector-map)
   (rename %hvector-map! c64vector-map!)
   (rename %hvector-for-each c64vector-for-each)
   (rename %hvector-count c64vector-count)
   (rename %hvector-cumulate c64vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while c64vector-take-while)
   (rename %hvector-take-while-right c64vector-take-while-right)
   (rename %hvector-drop-while c64vector-drop-while)
   (rename %hvector-drop-while-right c64vector-drop-while-right)
   (rename %hvector-index c64vector-index)
   (rename %hvector-index-right c64vector-index-right)
   (rename %hvector-skip c64vector-skip)
   (rename %hvector-skip-right c64vector-skip-right)
   (rename %hvector-any c64vector-any)
   (rename %hvector-every c64vector-every)
   (rename %hvector-partition c64vector-partition)
   (rename %hvector-filter c64vector-filter)
   (rename %hvector-remove c64vector-remove))
  ;; Mutators
  (export
   c64vector-set!
   (rename %hvector-swap! c64vector-swap!)
   c64vector-fill!
   (rename %hvector-reverse! c64vector-reverse!)
   c64vector-copy!
   (rename %hvector-reverse-copy! c64vector-reverse-copy!)
   (rename %hvector-unfold! c64vector-unfold!)
   (rename %hvector-unfold-right! c64vector-unfold-right!))
  ;; Conversion
  (export
   c64vector->list
   list->c64vector
   (rename reverse-%hvector->list reverse-c64vector->list)
   (rename reverse-list->%hvector reverse-list->c64vector)
   c64vector->vector
   vector->c64vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-c64vector-generator)
   (rename %hvector-comparator c64vector-comparator)
   (rename write-%hvector write-c64vector))
  (begin
    (define make-%hvector make-c64vector)
    (define %hvector c64vector)
    (define %hvector? c64vector?)
    (define %hvector-length c64vector-length)
    (define %hvector-ref c64vector-ref)
    (define %hvector-set! c64vector-set!)
    (define %hvector->list c64vector->list)
    (define list->%hvector list->c64vector)
    (define %hvector-copy c64vector-copy)
    (define %hvector-copy! c64vector-copy!)
    (define %hvector-fill! c64vector-fill!)
    (define %hvector-append c64vector-append)
    (define %hvector->vector c64vector->vector)
    (define vector->%hvector vector->c64vector)
    (define %h? c64?))
  (include "160/at-impl.scm"))
