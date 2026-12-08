;; SRFI 126, R6RS-based hashtables (design.md D21, "Hash tables"; docs/srfi.md; plan.md M15-23):
;; ours, over SRFI 125's tables, which are the same Java value (SHashTable): hashtable? holds for
;; every table, whichever library made it. Where a procedure means what (srfi 125)'s does, this is
;; that binding, under its R6RS name; 126/126.scm has the rest.
;;
;; Weak tables take effect: weak-key, weak-value and weak-key-and-value hold their keys or values
;; as Java weak references, and an entry whose key or value is collected is deleted. Ephemeral
;; tables are an error (the JVM has no ephemerons). No external representation and no quasiquote
;; of tables, both optional in SRFI 126.
;;
;; equal-hash is equal?'s hash, (srfi 125)'s (a record by identity); string-hash, string-ci-hash,
;; symbol-hash and hash-salt are (srfi 128)'s, so importing (srfi 125) or (srfi 128) too imports
;; each of them once.
(define-library (srfi 126)
  (import (scheme base)
          (scheme case-lambda)
          (scheme char)
          (only (srfi 128) string-hash string-ci-hash symbol-hash hash-salt)
          (rename (only (srfi 125)
                        hash-table? hash-table-size hash-table-ref/default hash-table-set!
                        hash-table-delete! hash-table-contains? hash-table-intern!
                        hash-table-keys hash-table-values hash-table-entries hash-table-walk
                        hash-table-map! hash-table-prune! hash-table-for-each hash-table-fold
                        hash-table-map->list hash-table-find hash-table-empty? hash-table-pop!
                        hash-table-equivalence-function hash-table-mutable?)
                  (hash-table? hashtable?)
                  (hash-table-size hashtable-size)
                  (hash-table-set! hashtable-set!)
                  (hash-table-delete! hashtable-delete!)
                  (hash-table-contains? hashtable-contains?)
                  (hash-table-intern! hashtable-intern!)
                  (hash-table-keys hashtable-key-list)
                  (hash-table-values hashtable-value-list)
                  (hash-table-entries hashtable-entry-lists)
                  (hash-table-walk hashtable-walk)
                  (hash-table-empty? hashtable-empty?)
                  (hash-table-pop! hashtable-pop!)
                  (hash-table-equivalence-function hashtable-equivalence-function)
                  (hash-table-mutable? hashtable-mutable?))
          (rename (only (r7rs %primitives)
                        %srfi-125-make %srfi-125-copy %srfi-125-hash-table-clear!
                        %srfi-125-hash-function %srfi-125-equal-hash %srfi-126-hashtable-weakness
                        %srfi-126-hashtable-keys %srfi-126-hashtable-values %srfi-126-hashtable-entries)
                  (%srfi-125-make %make)
                  (%srfi-125-copy %copy)
                  (%srfi-125-hash-table-clear! %hash-table-clear!)
                  (%srfi-125-hash-function %hash-function)
                  (%srfi-125-equal-hash equal-hash)
                  (%srfi-126-hashtable-weakness %hashtable-weakness)
                  (%srfi-126-hashtable-keys hashtable-keys)
                  (%srfi-126-hashtable-values hashtable-values)
                  (%srfi-126-hashtable-entries hashtable-entries)))
  ;; Constructors
  (export make-eq-hashtable make-eqv-hashtable make-hashtable
          alist->eq-hashtable alist->eqv-hashtable alist->hashtable weakness)
  ;; Procedures
  (export hashtable? hashtable-size hashtable-ref hashtable-set! hashtable-delete!
          hashtable-contains? hashtable-lookup hashtable-update! hashtable-intern!
          hashtable-copy hashtable-clear! hashtable-empty-copy
          hashtable-keys hashtable-values hashtable-entries
          hashtable-key-list hashtable-value-list hashtable-entry-lists
          hashtable-walk hashtable-update-all! hashtable-prune! hashtable-merge!
          hashtable-sum hashtable-map->lset hashtable-find
          hashtable-empty? hashtable-pop! hashtable-inc! hashtable-dec!)
  ;; Inspection
  (export hashtable-equivalence-function hashtable-hash-function hashtable-weakness
          hashtable-mutable?)
  ;; Hash functions
  (export hash-salt equal-hash string-hash string-ci-hash symbol-hash)
  (include "126/126.scm"))
