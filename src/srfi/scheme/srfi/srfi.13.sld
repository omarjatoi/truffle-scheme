;; SRFI 13, String Libraries (design.md D21; docs/srfi.md): Olin Shivers's reference
;; implementation, from the SRFI 13 repository's srfi-13.scm, under its own notice, which
;; 13/srfi-13.scm keeps with what changed. It is the kernel that (srfi 130) and (srfi 152) include
;; too; its searches, prefixes and hashes are the Java primitives of SrfiStrPrimitives.java.
;;
;; The R7RS procedures SRFI 13 names are R7RS's, re-exported (D21): those R7RS-small already
;; extends as SRFI 13 does (string->list, string-copy, string-fill!, string-copy!) and the R5RS
;; ones SRFI 13 takes as they are. Importing (srfi 13) and (scheme base) together is one binding
;; of each. SRFI 13's string-map, string-for-each, string-upcase and string-downcase are its own,
;; which take a start and an end (string-map one string, string-for-each one string): importing
;; one of them with R7RS's is a conflict (design.md D7). Its char-sets are SRFI 14's.
(define-library (srfi 13)
  (import (except (scheme base) string-map string-for-each)
          (except (scheme char) string-upcase string-downcase)
          (only (srfi 14) char-set? char-set-contains? char-set:graphic)
          (rename (only (r7rs %primitives)
                        %srfi-129-char-title-case? %srfi-129-char-titlecase
                        %srfi-13-string-contains %srfi-13-string-contains-ci
                        %srfi-13-string-prefix-length %srfi-13-string-suffix-length
                        %srfi-13-string-prefix-length-ci %srfi-13-string-suffix-length-ci
                        %srfi-13-string-prefix? %srfi-13-string-suffix?
                        %srfi-13-string-prefix-ci? %srfi-13-string-suffix-ci?
                        %srfi-13-string-hash %srfi-13-string-hash-ci)
                  (%srfi-129-char-title-case? char-title-case?)
                  (%srfi-129-char-titlecase char-titlecase)
                  (%srfi-13-string-contains string-contains)
                  (%srfi-13-string-contains-ci string-contains-ci)
                  (%srfi-13-string-prefix-length string-prefix-length)
                  (%srfi-13-string-suffix-length string-suffix-length)
                  (%srfi-13-string-prefix-length-ci string-prefix-length-ci)
                  (%srfi-13-string-suffix-length-ci string-suffix-length-ci)
                  (%srfi-13-string-prefix? string-prefix?)
                  (%srfi-13-string-suffix? string-suffix?)
                  (%srfi-13-string-prefix-ci? string-prefix-ci?)
                  (%srfi-13-string-suffix-ci? string-suffix-ci?)
                  (%srfi-13-string-hash string-hash)
                  (%srfi-13-string-hash-ci string-hash-ci)))
  (export
   ;; Predicates
   string? string-null? string-every string-any
   ;; Constructors
   make-string string string-tabulate
   ;; List and string conversion
   string->list list->string reverse-list->string string-join
   ;; Selection
   string-length string-ref string-copy substring/shared string-copy!
   string-take string-take-right string-drop string-drop-right string-pad string-pad-right
   string-trim string-trim-right string-trim-both
   ;; Modification
   string-set! string-fill!
   ;; Comparison
   string-compare string-compare-ci
   string<> string= string< string> string<= string>=
   string-ci<> string-ci= string-ci< string-ci> string-ci<= string-ci>=
   string-hash string-hash-ci
   ;; Prefixes and suffixes
   string-prefix-length string-suffix-length string-prefix-length-ci string-suffix-length-ci
   string-prefix? string-suffix? string-prefix-ci? string-suffix-ci?
   ;; Searching
   string-index string-index-right string-skip string-skip-right string-count
   string-contains string-contains-ci
   ;; Alphabetic case mapping
   string-titlecase string-upcase string-downcase
   string-titlecase! string-upcase! string-downcase!
   ;; Reverse and append
   string-reverse string-reverse! string-append string-concatenate
   string-concatenate/shared string-append/shared
   string-concatenate-reverse string-concatenate-reverse/shared
   ;; Fold, unfold and map
   string-map string-map! string-fold string-fold-right string-unfold string-unfold-right
   string-for-each string-for-each-index
   ;; Replicate and rotate
   xsubstring string-xcopy!
   ;; Miscellaneous: insertion, parsing
   string-replace string-tokenize
   ;; Filtering and deleting
   string-filter string-delete
   ;; Low-level procedures
   string-parse-start+end string-parse-final-start+end let-string-start+end
   check-substring-spec substring-spec-ok?
   make-kmp-restart-vector kmp-step string-kmp-partial-search)
  (include "13/srfi-13.scm"))
