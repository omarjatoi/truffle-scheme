;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 c128) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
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
                  (%srfi-160-make-c128vector make-c128vector)
                  (%srfi-160-c128vector c128vector)
                  (%srfi-160-c128vector? c128vector?)
                  (%srfi-160-c128vector-length c128vector-length)
                  (%srfi-160-c128vector-ref c128vector-ref)
                  (%srfi-160-c128vector-set! c128vector-set!)
                  (%srfi-160-c128vector->list c128vector->list)
                  (%srfi-160-list->c128vector list->c128vector)
                  (%srfi-160-c128vector-copy c128vector-copy)
                  (%srfi-160-c128vector-copy! c128vector-copy!)
                  (%srfi-160-c128vector-fill! c128vector-fill!)
                  (%srfi-160-c128vector-append c128vector-append)
                  (%srfi-160-c128vector->vector c128vector->vector)
                  (%srfi-160-vector->c128vector vector->c128vector)
                  (%srfi-160-c128? c128?)))
  ;; Constructors
  (export
   make-c128vector
   c128vector
   (rename %hvector-unfold c128vector-unfold)
   (rename %hvector-unfold-right c128vector-unfold-right)
   c128vector-copy
   (rename %hvector-reverse-copy c128vector-reverse-copy)
   c128vector-append
   (rename %hvector-concatenate c128vector-concatenate)
   (rename %hvector-append-subvectors c128vector-append-subvectors))
  ;; Predicates
  (export
   c128?
   c128vector?
   (rename %hvector-empty? c128vector-empty?)
   (rename %hvector= c128vector=))
  ;; Selectors
  (export
   c128vector-ref
   c128vector-length)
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
   c128vector-set!
   (rename %hvector-swap! c128vector-swap!)
   c128vector-fill!
   (rename %hvector-reverse! c128vector-reverse!)
   c128vector-copy!
   (rename %hvector-reverse-copy! c128vector-reverse-copy!)
   (rename %hvector-unfold! c128vector-unfold!)
   (rename %hvector-unfold-right! c128vector-unfold-right!))
  ;; Conversion
  (export
   c128vector->list
   list->c128vector
   (rename reverse-%hvector->list reverse-c128vector->list)
   (rename reverse-list->%hvector reverse-list->c128vector)
   c128vector->vector
   vector->c128vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-c128vector-generator)
   (rename %hvector-comparator c128vector-comparator)
   (rename write-%hvector write-c128vector))
  (begin
    (define make-%hvector make-c128vector)
    (define %hvector c128vector)
    (define %hvector? c128vector?)
    (define %hvector-length c128vector-length)
    (define %hvector-ref c128vector-ref)
    (define %hvector-set! c128vector-set!)
    (define %hvector->list c128vector->list)
    (define list->%hvector list->c128vector)
    (define %hvector-copy c128vector-copy)
    (define %hvector-copy! c128vector-copy!)
    (define %hvector-fill! c128vector-fill!)
    (define %hvector-append c128vector-append)
    (define %hvector->vector c128vector->vector)
    (define vector->%hvector vector->c128vector)
    (define %h? c128?))
  (include "160/at-impl.scm"))
