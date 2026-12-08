;; SRFI 14, Character-set Library (design.md D21; docs/srfi.md): ours, not the reference
;; implementation, whose sets are bit strings of Latin-1. A char-set is a record that holds an
;; inversion list of code points, its bits; the Java primitives of SrfiStrPrimitives.java build
;; and combine the bits, and 14/char-sets.scm has the procedures, the n-ary set algebra and
;; everything that calls a procedure (AGENTS.md rule 1).
;;
;; The standard sets are full Unicode, from the JDK's tables (design.md D9), by the definitions of
;; SRFI 14's Post-finalization note 1 (the SRFI 14 repository's contrib/unicode-2019): so
;; char-set:letter, char-set:digit, char-set:whitespace, char-set:upper-case and
;; char-set:lower-case hold exactly the characters that (scheme char)'s char-alphabetic?,
;; char-numeric?, char-whitespace?, char-upper-case? and char-lower-case? accept.
;;
;; The linear-update procedures (char-set-adjoin! ...) change nothing and return a new set, which
;; SRFI 14 allows ("allowed, but not required, to side-effect").
(define-library (srfi 14)
  (import (scheme base)
          (only (r7rs %primitives)
                %srfi-14-adjoin %srfi-14-delete %srfi-14-string %srfi-14-range %srfi-14-contains?
                %srfi-14-size %srfi-14-union %srfi-14-intersection %srfi-14-difference
                %srfi-14-xor %srfi-14-complement %srfi-14-subset? %srfi-14-hash %srfi-14-list
                %srfi-14-string-of %srfi-14-next %srfi-14-standard))
  (export
   ;; Predicates and comparison
   char-set? char-set= char-set<= char-set-hash
   ;; Iterating over character sets
   char-set-cursor char-set-ref char-set-cursor-next end-of-char-set?
   char-set-fold char-set-unfold char-set-unfold! char-set-for-each char-set-map
   ;; Creating character sets
   char-set-copy char-set list->char-set string->char-set list->char-set! string->char-set!
   char-set-filter ucs-range->char-set ->char-set char-set-filter! ucs-range->char-set!
   ;; Querying character sets
   char-set->list char-set->string char-set-size char-set-count char-set-contains?
   char-set-every char-set-any
   ;; Character-set algebra
   char-set-adjoin char-set-delete char-set-adjoin! char-set-delete!
   char-set-complement char-set-union char-set-intersection
   char-set-complement! char-set-union! char-set-intersection!
   char-set-difference char-set-xor char-set-diff+intersection
   char-set-difference! char-set-xor! char-set-diff+intersection!
   ;; Standard character sets
   char-set:lower-case char-set:upper-case char-set:title-case char-set:letter char-set:digit
   char-set:letter+digit char-set:graphic char-set:printing char-set:whitespace
   char-set:iso-control char-set:punctuation char-set:symbol char-set:hex-digit char-set:blank
   char-set:ascii char-set:empty char-set:full)
  (include "14/char-sets.scm"))
