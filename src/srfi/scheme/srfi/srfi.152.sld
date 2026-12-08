;; SRFI 152, String Library (reduced) (design.md D21; docs/srfi.md): SRFI 13's kernel
;; (13/srfi-13.scm, Olin Shivers's reference implementation), with what SRFI 152 adds to it in
;; 130/split.scm (string-split, string-replicate, string-remove, as SRFI 130's) and
;; 152/srfi-152.scm (its unfolders, the take-while family, string-span, string-break and
;; string-segment). Every string it returns is newly allocated, as SRFI 152 requires.
;;
;; The R7RS procedures SRFI 152 names are R7RS's, re-exported (D21), string-map and
;; string-for-each among them: SRFI 152 says it "is inherently compatible with R7RS-small", and
;; importing (srfi 152) and (scheme base) together is one binding of each. So its comparisons
;; take two or more strings, as R7RS's do, and string-map's procedure returns a character, not
;; the string its sample's may.
(define-library (srfi 152)
  (import (except (scheme base) string-map string-for-each)
          (rename (only (scheme base) string-map string-for-each)
                  (string-map %r7rs-string-map)
                  (string-for-each %r7rs-string-for-each))
          (except (scheme char) string-upcase string-downcase)
          (rename (only (r7rs %primitives)
                        %srfi-129-char-title-case? %srfi-129-char-titlecase
                        %srfi-13-string-contains %srfi-13-string-contains-ci
                        %srfi-130-string-contains-right
                        %srfi-13-string-prefix-length %srfi-13-string-suffix-length
                        %srfi-13-string-prefix-length-ci %srfi-13-string-suffix-length-ci
                        %srfi-13-string-prefix? %srfi-13-string-suffix?)
                  (%srfi-129-char-title-case? char-title-case?)
                  (%srfi-129-char-titlecase char-titlecase)
                  (%srfi-13-string-contains string-contains)
                  (%srfi-13-string-contains-ci string-contains-ci)
                  (%srfi-130-string-contains-right string-contains-right)
                  (%srfi-13-string-prefix-length string-prefix-length)
                  (%srfi-13-string-suffix-length string-suffix-length)
                  (%srfi-13-string-prefix-length-ci string-prefix-length-ci)
                  (%srfi-13-string-suffix-length-ci string-suffix-length-ci)
                  (%srfi-13-string-prefix? string-prefix?)
                  (%srfi-13-string-suffix? string-suffix?)))
  (export
   ;; Predicates
   string? string-null? string-every string-any
   ;; Constructors
   make-string string string-tabulate
   (rename %string-unfold/152 string-unfold) (rename %string-unfold-right/152 string-unfold-right)
   ;; Conversion
   string->vector string->list vector->string list->string
   reverse-list->string
   ;; Selection
   string-length string-ref substring string-copy
   string-take string-take-right string-drop string-drop-right string-pad string-pad-right
   string-trim string-trim-right string-trim-both
   ;; Replacement
   string-replace
   ;; Comparison
   string=? string-ci=? string<? string-ci<? string>? string-ci>? string<=? string-ci<=?
   string>=? string-ci>=?
   ;; Prefixes and suffixes
   string-prefix-length string-suffix-length string-prefix? string-suffix?
   ;; Searching
   string-index string-index-right string-skip string-skip-right
   string-contains string-contains-right
   string-take-while string-take-while-right string-drop-while string-drop-while-right
   string-break string-span
   ;; Concatenation
   string-append string-concatenate string-concatenate-reverse string-join
   ;; Fold and map and friends
   string-fold string-fold-right
   (rename %r7rs-string-map string-map) (rename %r7rs-string-for-each string-for-each)
   string-count string-filter string-remove
   ;; Replication and splitting
   string-replicate string-segment string-split
   ;; Input-output
   read-string write-string
   ;; Mutation
   string-set! string-fill! string-copy!)
  (include "13/srfi-13.scm" "130/split.scm" "152/srfi-152.scm"))
