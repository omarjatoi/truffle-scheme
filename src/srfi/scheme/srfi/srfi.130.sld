;; SRFI 130, Cursor-based string library (design.md D21; docs/srfi.md): SRFI 13's kernel
;; (13/srfi-13.scm, Olin Shivers's reference implementation), with what SRFI 130 adds to it in
;; 130/split.scm (string-split, string-replicate, string-remove) and 130/srfi-130.scm (the
;; cursors and the searches that return them).
;;
;; A cursor is an index, which SRFI 130 permits: a string is an array of code points here
;; (design.md D1), so an index is as cheap as a cursor could be. So string-ref/cursor,
;; substring/cursors, string-copy/cursors, string->list/cursors and string->vector/cursors are
;; R7RS's string-ref, substring, string-copy, string->list and string->vector, renamed, and every
;; procedure takes indexes or cursors alike. The R7RS procedures SRFI 130 names are R7RS's,
;; re-exported (D21). Its predicates may be characters or SRFI 14 char-sets too, as SRFI 13's are.
(define-library (srfi 130)
  (import (except (scheme base) string-map string-for-each)
          (except (scheme char) string-upcase string-downcase)
          (only (srfi 14) char-set? char-set-contains? char-set:graphic)
          (rename (only (r7rs %primitives)
                        %srfi-129-char-title-case? %srfi-129-char-titlecase
                        %srfi-13-string-contains %srfi-13-string-contains-ci
                        %srfi-130-string-contains-right
                        %srfi-13-string-prefix-length %srfi-13-string-suffix-length
                        %srfi-13-string-prefix-length-ci %srfi-13-string-suffix-length-ci
                        %srfi-13-string-prefix? %srfi-13-string-suffix?
                        %srfi-13-string-prefix-ci? %srfi-13-string-suffix-ci?)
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
                  (%srfi-13-string-suffix? string-suffix?)
                  (%srfi-13-string-prefix-ci? string-prefix-ci?)
                  (%srfi-13-string-suffix-ci? string-suffix-ci?)))
  (export
   ;; Cursor operations
   string-cursor? (rename string-ref string-ref/cursor)
   string-cursor-start string-cursor-end string-cursor-next string-cursor-prev
   string-cursor-forward string-cursor-back
   string-cursor=? string-cursor<? string-cursor>? string-cursor<=? string-cursor>=?
   string-cursor-diff string-cursor->index string-index->cursor
   ;; Predicates
   string-null? string-every string-any
   ;; Constructors
   string-tabulate string-unfold string-unfold-right
   ;; Conversion
   (rename string->list string->list/cursors) (rename string->vector string->vector/cursors)
   reverse-list->string string-join
   ;; Selection
   string-ref (rename substring substring/cursors) (rename string-copy string-copy/cursors)
   string-take string-take-right string-drop string-drop-right string-pad string-pad-right
   string-trim string-trim-right string-trim-both
   ;; Prefixes and suffixes
   string-prefix-length string-suffix-length string-prefix? string-suffix?
   ;; Searching
   (rename %string-index/cursor string-index) (rename %string-index-right/cursor string-index-right)
   (rename %string-skip/cursor string-skip) (rename %string-skip-right/cursor string-skip-right)
   string-contains string-contains-right
   ;; The whole string
   string-reverse string-concatenate string-concatenate-reverse string-fold string-fold-right
   string-for-each-cursor string-replicate string-count string-replace string-split
   string-filter string-remove)
  (include "13/srfi-13.scm" "130/split.scm" "130/srfi-130.scm"))
