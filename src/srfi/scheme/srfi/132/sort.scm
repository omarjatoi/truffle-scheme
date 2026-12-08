;;; The sort package -- general sort & merge procedures
;;;
;;; Copyright (c) 1998 by Olin Shivers.
;;; You may do as you please with this code, as long as you do not delete this
;;; notice or hold me responsible for any outcome related to its use.
;;; Olin Shivers 10/98.

;;; truffle-scheme (design.md D21): from the SRFI 132 repository's
;;; sorting/sort.scm (commit 3e94af40ac389bb9dfd020e3f47728a470d61ec3),
;;; included by srfi.132.sld. What changed: list-sort is the list merge sort
;;; (below).

;;; This file just defines the general sort API in terms of some
;;; algorithm-specific calls.

;;; truffle-scheme: list-sort is the list merge sort, where upstream heap-sorted
;;; a vector of the list's elements, which took three times as long on a million
;;; elements here, compiled.
(define list-sort list-merge-sort)

(define list-sort! list-merge-sort!)

(define list-stable-sort  list-merge-sort)
(define list-stable-sort! list-merge-sort!)

(define vector-sort  vector-quick-sort)
(define vector-sort! vector-quick-sort!)

(define vector-stable-sort  vector-merge-sort)
(define vector-stable-sort! vector-merge-sort!)

