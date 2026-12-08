;; SRFI 133, Vector Library (R7RS-compatible) (design.md D21; docs/srfi.md): the sample
;; implementation, from the SRFI 133 repository's vectors/vectors-impl.scm (commit 12923135eeeb),
;; under its notice (public domain, else the SRFI's MIT licence), which 133/vectors-impl.scm keeps
;; with what changed.
;;
;; The R7RS procedures SRFI 133 names are R7RS's, re-exported (D21): SRFI 133 defines them as
;; R7RS does (vector-map, vector-for-each, vector-fill!, vector-copy, ...), so importing (srfi 133)
;; and (scheme base) together is one binding of each, and they stay on the prelude's fast paths.
(define-library (srfi 133)
  (import (scheme base)
          (scheme cxr))
  (export
   ;; Constructors
   make-vector vector vector-unfold vector-unfold-right vector-copy vector-reverse-copy
   vector-append vector-concatenate vector-append-subvectors
   ;; Predicates
   vector? vector-empty? vector=
   ;; Selectors
   vector-ref vector-length
   ;; Iteration
   vector-fold vector-fold-right vector-map vector-map! vector-for-each vector-count
   vector-cumulate
   ;; Searching
   vector-index vector-index-right vector-skip vector-skip-right vector-binary-search
   vector-any vector-every vector-partition
   ;; Mutators
   vector-set! vector-swap! vector-fill! vector-reverse! vector-copy! vector-reverse-copy!
   vector-unfold! vector-unfold-right!
   ;; Conversion
   vector->list reverse-vector->list list->vector reverse-list->vector vector->string
   string->vector)
  (include "133/vectors-impl.scm"))
