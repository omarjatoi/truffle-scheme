;; SRFI 43, Vector library (design.md D21; docs/srfi.md): superseded by SRFI 133, and
;; incompatible with it (43's vector-map, vector-for-each, vector-fold and the others pass the
;; index to their procedure first), so its own: the sample implementation, from the SRFI 43
;; repository's vector-lib.scm (commit 6e436e4699e0), under its notice (public domain), which
;; 43/vector-lib.scm keeps with what changed.
;;
;; The procedures SRFI 43 defines as R7RS does are R7RS's, re-exported (D21). Its vector-copy
;; (which takes a fill for an end past the vector's), vector-map and vector-for-each are not
;; R7RS's: a program that imports (srfi 43) and (scheme base) leaves those out of one of them, or
;; renames them (R7RS 5.2).
(define-library (srfi 43)
  (import (except (scheme base) vector-copy vector-map vector-for-each)
          (scheme cxr))
  (export
   ;; Constructors
   make-vector vector vector-unfold vector-unfold-right vector-copy vector-reverse-copy
   vector-append vector-concatenate
   ;; Predicates
   vector? vector-empty? vector=
   ;; Selectors
   vector-ref vector-length
   ;; Iteration
   vector-fold vector-fold-right vector-map vector-map! vector-for-each vector-count
   ;; Searching
   vector-index vector-skip vector-index-right vector-skip-right vector-binary-search
   vector-any vector-every
   ;; Mutators
   vector-set! vector-swap! vector-fill! vector-reverse! vector-copy! vector-reverse-copy!
   ;; Conversion
   vector->list reverse-vector->list list->vector reverse-list->vector)
  (include "43/vector-lib.scm"))
