;; SRFI 210, Procedures and Syntax for Multiple Values (design.md D21; docs/srfi.md): the
;; repository's srfi/210.sld (commit 2ed2477a00c8), its sample, 210/210.scm (its notice, its one
;; change and its tail positions). Its boxes are SRFI 195's, (srfi 195)'s box and unbox (D21,
;; "Boxes"). The sample also imports R7RS-large's (scheme list), which D21 leaves out, but uses
;; none of its names (its map and append are (scheme base)'s), so nothing takes its place: an
;; import of (srfi 1) would load SRFI 1's library for no binding.
(define-library (srfi 210)
  (export apply/mv
          call/mv
          list/mv
          vector/mv
          box/mv
          value/mv
          coarity
          set!-values
          with-values
          case-receive
          bind/mv
          list-values
          vector-values
          box-values
          value
          identity
          compose-left
          compose-right
          map-values
          bind/list
          bind/box
          bind)
  (import (scheme base)
          (scheme case-lambda)
          (srfi 195))
  (include "210/210.scm"))
