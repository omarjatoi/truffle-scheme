;; SRFI 101, Purely Functional Random-Access Pairs and Lists: its syntax, the library the SRFI names
;; (srfi :101 random-access-lists syntax), as (srfi 101 syntax) (design.md D21; docs/srfi.md): the
;; sample's quote, whose quoted pairs are random-access pairs, from the SRFI 101 repository's
;; srfi-101.sls (commit 3b7263ef4f82) under its MIT notice, which 101/quote.scm keeps with what
;; changed. A program that imports it with (scheme base) excludes or renames (scheme base)'s
;; quote; 'datum is then this quote too, as the reader makes it (quote datum).
(define-library (srfi 101 syntax)
  (import (scheme base)
          (rename (only (srfi 101 procedures) cons) (cons ra:cons))
          (only (srfi 125) make-hash-table hash-table-ref/default hash-table-set!)
          (only (srfi 128) make-eq-comparator))
  (export (rename ra:quote quote))
  (include "101/quote.scm"))
