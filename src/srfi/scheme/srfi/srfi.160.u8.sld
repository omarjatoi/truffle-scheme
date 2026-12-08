;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 u8) (design.md D21, "Homogeneous
;; numeric vectors"; docs/srfi.md). The sample implementation's srfi/160/at.sld for the type, from
;; the SRFI 160 repository (commit f75ac22b3b83, under the SRFI's MIT licence, which
;; 160/at-impl.scm keeps). Its make, constructor, predicates, length, ref, set!, conversions
;; and bulk copies are R7RS's bytevector procedures, re-exported where they mean the same (a
;; u8vector is a bytevector), else Java primitives (SrfiVecPrimitives); the rest is
;; 160/at-impl.scm, which each type's library includes over its own procedures, bound to
;; the %hvector names it uses, and whose definitions it exports renamed to the type's. The
;; primitives are imported and exported under their own names, the ones their messages give
;; (D21, "Primitives' names and files"), the binding (srfi 160 base) exports.
(define-library (srfi 160 u8)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme cxr)
          (scheme inexact)
          (scheme write)
          (srfi 128)
          (rename (only (scheme base)
                        make-bytevector bytevector bytevector?
                        bytevector-length bytevector-u8-ref bytevector-u8-set!
                        bytevector-copy bytevector-copy! bytevector-append)
                  (make-bytevector make-%hvector)
                  (bytevector %hvector)
                  (bytevector? %hvector?)
                  (bytevector-length %hvector-length)
                  (bytevector-u8-ref %hvector-ref)
                  (bytevector-u8-set! %hvector-set!)
                  (bytevector-copy %hvector-copy)
                  (bytevector-copy! %hvector-copy!)
                  (bytevector-append %hvector-append))
          (rename (only (r7rs %primitives)
                        %srfi-160-u8vector->list %srfi-160-list->u8vector %srfi-160-u8vector-fill!
                        %srfi-160-u8vector->vector %srfi-160-vector->u8vector %srfi-160-u8?)
                  (%srfi-160-u8vector->list u8vector->list)
                  (%srfi-160-list->u8vector list->u8vector)
                  (%srfi-160-u8vector-fill! u8vector-fill!)
                  (%srfi-160-u8vector->vector u8vector->vector)
                  (%srfi-160-vector->u8vector vector->u8vector)
                  (%srfi-160-u8? u8?)))
  ;; Constructors
  (export
   (rename make-%hvector make-u8vector)
   (rename %hvector u8vector)
   (rename %hvector-unfold u8vector-unfold)
   (rename %hvector-unfold-right u8vector-unfold-right)
   (rename %hvector-copy u8vector-copy)
   (rename %hvector-reverse-copy u8vector-reverse-copy)
   (rename %hvector-append u8vector-append)
   (rename %hvector-concatenate u8vector-concatenate)
   (rename %hvector-append-subvectors u8vector-append-subvectors))
  ;; Predicates
  (export
   u8?
   (rename %hvector? u8vector?)
   (rename %hvector-empty? u8vector-empty?)
   (rename %hvector= u8vector=))
  ;; Selectors
  (export
   (rename %hvector-ref u8vector-ref)
   (rename %hvector-length u8vector-length))
  ;; Iteration
  (export
   (rename %hvector-take u8vector-take)
   (rename %hvector-take-right u8vector-take-right)
   (rename %hvector-drop u8vector-drop)
   (rename %hvector-drop-right u8vector-drop-right)
   (rename %hvector-segment u8vector-segment)
   (rename %hvector-fold u8vector-fold)
   (rename %hvector-fold-right u8vector-fold-right)
   (rename %hvector-map u8vector-map)
   (rename %hvector-map! u8vector-map!)
   (rename %hvector-for-each u8vector-for-each)
   (rename %hvector-count u8vector-count)
   (rename %hvector-cumulate u8vector-cumulate))
  ;; Searching
  (export
   (rename %hvector-take-while u8vector-take-while)
   (rename %hvector-take-while-right u8vector-take-while-right)
   (rename %hvector-drop-while u8vector-drop-while)
   (rename %hvector-drop-while-right u8vector-drop-while-right)
   (rename %hvector-index u8vector-index)
   (rename %hvector-index-right u8vector-index-right)
   (rename %hvector-skip u8vector-skip)
   (rename %hvector-skip-right u8vector-skip-right)
   (rename %hvector-any u8vector-any)
   (rename %hvector-every u8vector-every)
   (rename %hvector-partition u8vector-partition)
   (rename %hvector-filter u8vector-filter)
   (rename %hvector-remove u8vector-remove))
  ;; Mutators
  (export
   (rename %hvector-set! u8vector-set!)
   (rename %hvector-swap! u8vector-swap!)
   u8vector-fill!
   (rename %hvector-reverse! u8vector-reverse!)
   (rename %hvector-copy! u8vector-copy!)
   (rename %hvector-reverse-copy! u8vector-reverse-copy!)
   (rename %hvector-unfold! u8vector-unfold!)
   (rename %hvector-unfold-right! u8vector-unfold-right!))
  ;; Conversion
  (export
   u8vector->list
   list->u8vector
   (rename reverse-%hvector->list reverse-u8vector->list)
   (rename reverse-list->%hvector reverse-list->u8vector)
   u8vector->vector
   vector->u8vector)
  ;; Misc
  (export
   (rename make-%hvector-generator make-u8vector-generator)
   (rename %hvector-comparator u8vector-comparator)
   (rename write-%hvector write-u8vector))
  (begin
    (define %hvector->list u8vector->list)
    (define list->%hvector list->u8vector)
    (define %hvector-fill! u8vector-fill!)
    (define %hvector->vector u8vector->vector)
    (define vector->%hvector vector->u8vector)
    (define %h? u8?))
  (include "160/at-impl.scm"))
