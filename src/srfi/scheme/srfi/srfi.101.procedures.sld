;; SRFI 101, Purely Functional Random-Access Pairs and Lists: its procedures, the library the SRFI
;; names (srfi :101 random-access-lists procedures), as (srfi 101 procedures) (design.md D21;
;; docs/srfi.md). David Van Horn's sample, from the SRFI 101 repository's srfi-101.sls (commit
;; 3b7263ef4f82), ported to R7RS under its MIT notice, which 101/srfi-101.scm keeps with what
;; changed. Its exports are the sample's but quote, with length<=?, which the SRFI specifies.
;;
;; A random-access pair is a record of its own type: pair?, car and the rest are this library's,
;; not R7RS's, and a program that imports them with (scheme base) excludes or renames (scheme
;; base)'s (R7RS section 5.2). null? is R7RS's, re-exported, as the SRFI says it is. eq? and eqv?
;; treat random-access pairs as records, as the SRFI asks; equal? does too, as in the sample: the
;; SRFI's equal? descends into them, but neither the sample nor its test exports one (the test
;; imports R6RS's with the library), so no library here does.
(define-library (srfi 101 procedures)
  (import (scheme base)
          (scheme case-lambda))
  (export null?
          (rename ra:pair? pair?)
          (rename ra:cons cons)
          (rename ra:car car)
          (rename ra:cdr cdr)
          (rename ra:caar caar)
          (rename ra:cadr cadr)
          (rename ra:cddr cddr)
          (rename ra:cdar cdar)
          (rename ra:caaar caaar)
          (rename ra:caadr caadr)
          (rename ra:caddr caddr)
          (rename ra:cadar cadar)
          (rename ra:cdaar cdaar)
          (rename ra:cdadr cdadr)
          (rename ra:cdddr cdddr)
          (rename ra:cddar cddar)
          (rename ra:caaaar caaaar)
          (rename ra:caaadr caaadr)
          (rename ra:caaddr caaddr)
          (rename ra:caadar caadar)
          (rename ra:cadaar cadaar)
          (rename ra:cadadr cadadr)
          (rename ra:cadddr cadddr)
          (rename ra:caddar caddar)
          (rename ra:cdaaar cdaaar)
          (rename ra:cdaadr cdaadr)
          (rename ra:cdaddr cdaddr)
          (rename ra:cdadar cdadar)
          (rename ra:cddaar cddaar)
          (rename ra:cddadr cddadr)
          (rename ra:cddddr cddddr)
          (rename ra:cdddar cdddar)
          (rename ra:list? list?)
          (rename ra:list list)
          (rename ra:make-list make-list)
          (rename ra:length length)
          (rename ra:length<=? length<=?)
          (rename ra:append append)
          (rename ra:reverse reverse)
          (rename ra:list-tail list-tail)
          (rename ra:list-ref list-ref)
          (rename ra:list-set list-set)
          (rename ra:list-ref/update list-ref/update)
          (rename ra:map map)
          (rename ra:for-each for-each)
          (rename ra:random-access-list->linear-access-list
                  random-access-list->linear-access-list)
          (rename ra:linear-access-list->random-access-list
                  linear-access-list->random-access-list))
  (include "101/srfi-101.scm"))
