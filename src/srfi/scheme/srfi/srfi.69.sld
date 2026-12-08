;; SRFI 69, Basic hash tables, superseded by SRFI 125, which keeps its names as deprecated ones
;; (design.md D21, "Hash tables", class c; docs/srfi.md; plan.md M15-22): (srfi 125)'s procedures,
;; re-exported, but for four that SRFI 69 defines otherwise:
;; - make-hash-table and alist->hash-table, whose equality predicate defaults to equal?;
;; - hash-table-copy, whose copy is mutable: SRFI 69 has no immutable tables, where SRFI 125's
;;   copies are immutable unless asked otherwise;
;; - hash, which SRFI 69 asks to be good for equal?: equal?'s hash, which hashes a record or a
;;   procedure by identity, where SRFI 125's (SRFI 128's default-hash) gives them all one hash.
(define-library (srfi 69)
  (import (scheme base)
          (scheme case-lambda)
          (rename (only (srfi 125) make-hash-table alist->hash-table hash-table-copy)
                  (make-hash-table %make-hash-table)
                  (alist->hash-table %alist->hash-table)
                  (hash-table-copy %hash-table-copy))
          (only (srfi 125)
                hash-table? hash-table-equivalence-function hash-table-hash-function
                hash-table-ref hash-table-ref/default hash-table-set! hash-table-delete!
                hash-table-exists? hash-table-update! hash-table-update!/default
                hash-table-size hash-table-keys hash-table-values hash-table-walk hash-table-fold
                hash-table->alist hash-table-merge! string-hash string-ci-hash hash-by-identity)
          (rename (only (r7rs %primitives) %srfi-69-hash) (%srfi-69-hash hash)))
  (export make-hash-table hash-table? alist->hash-table
          hash-table-equivalence-function hash-table-hash-function
          hash-table-ref hash-table-ref/default hash-table-set! hash-table-delete!
          hash-table-exists? hash-table-update! hash-table-update!/default
          hash-table-size hash-table-keys hash-table-values hash-table-walk hash-table-fold
          hash-table->alist hash-table-copy hash-table-merge!
          hash string-hash string-ci-hash hash-by-identity)
  (begin
    (define make-hash-table
      (case-lambda
        (() (%make-hash-table equal?))
        ((equality . args) (apply %make-hash-table equality args))))

    (define alist->hash-table
      (case-lambda
        ((alist) (%alist->hash-table alist equal?))
        ((alist equality . args) (apply %alist->hash-table alist equality args))))

    (define (hash-table-copy ht)
      (%hash-table-copy ht #t))))
