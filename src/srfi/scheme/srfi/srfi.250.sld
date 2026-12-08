;; SRFI 250, Insertion-ordered hash tables (design.md D21, "Hash tables"; docs/srfi.md; plan.md
;; M15-23): ours, not the sample implementation. SRFI 125's tables, one Java value (SHashTable),
;; are insertion-ordered already, which SRFI 250 asks of another SRFI's tables that its procedures
;; take; so they are this SRFI's too. Where a procedure means what (srfi 125)'s does, this is that
;; binding; 250/250.scm has the ones SRFI 250 defines otherwise, over the core that reads and
;; changes a key's entry (125/core.scm), and the cursors are Java primitives: an entry's position
;; in the table's arrays, or -1 at the end.
(define-library (srfi 250)
  (import (scheme base)
          (scheme case-lambda)
          (scheme char)
          (only (srfi 128)
                comparator? comparator-hashable? comparator-type-test-predicate
                comparator-equality-predicate comparator-hash-function make-comparator)
          (only (srfi 125)
                hash-table? hash-table-contains? hash-table-empty? hash-table-mutable?
                hash-table-ref hash-table-ref/default hash-table-set! hash-table-delete!
                hash-table-update! hash-table-update!/default hash-table-clear! hash-table-size
                hash-table-find hash-table-count hash-table-for-each hash-table-map->list
                hash-table-fold hash-table-copy hash-table-empty-copy hash-table-union!
                hash-table-intersection! hash-table-difference! hash-table-xor!)
          (rename (only (srfi 125) hash-table-intern! hash-table-map! hash-table-hash-function)
                  (hash-table-intern! %intern!)
                  (hash-table-map! %map!)
                  (hash-table-hash-function %hash-function-or-default))
          (rename (only (r7rs %primitives)
                        %srfi-125-make %srfi-125-user? %srfi-125-builtin-ref %srfi-125-builtin-set!
                        %srfi-125-builtin-add! %srfi-125-builtin-delete! %srfi-125-candidates
                        %srfi-125-stored-ref %srfi-125-stored-set! %srfi-125-stored-delete!
                        %srfi-125-entries %srfi-125-equality %srfi-125-hash-function
                        %srfi-125-type-test
                        %srfi-250-hash-table-keys %srfi-250-hash-table-values
                        %srfi-250-hash-table-entries %srfi-250-hash-table->alist
                        %srfi-250-hash-table-pop! %srfi-250-hash-table-cursor-first
                        %srfi-250-hash-table-cursor-last %srfi-250-hash-table-cursor-next
                        %srfi-250-hash-table-cursor-previous %srfi-250-hash-table-cursor-key
                        %srfi-250-hash-table-cursor-value %srfi-250-hash-table-cursor-key+value
                        %srfi-250-hash-table-cursor-value-set! %srfi-250-hash-table-cursor-at-end?
                        %srfi-250-builtin-cursor %srfi-250-stored-cursor)
                  (%srfi-125-make %make)
                  (%srfi-125-user? %user?)
                  (%srfi-125-builtin-ref %builtin-ref)
                  (%srfi-125-builtin-set! %builtin-set!)
                  (%srfi-125-builtin-add! %builtin-add!)
                  (%srfi-125-builtin-delete! %builtin-delete!)
                  (%srfi-125-candidates %candidates)
                  (%srfi-125-stored-ref %stored-ref)
                  (%srfi-125-stored-set! %stored-set!)
                  (%srfi-125-stored-delete! %stored-delete!)
                  (%srfi-125-entries %entries)
                  (%srfi-125-equality %equality)
                  (%srfi-125-hash-function %hash-function)
                  (%srfi-125-type-test %type-test)
                  (%srfi-250-hash-table-keys hash-table-keys)
                  (%srfi-250-hash-table-values hash-table-values)
                  (%srfi-250-hash-table-entries hash-table-entries)
                  (%srfi-250-hash-table->alist hash-table->alist)
                  (%srfi-250-hash-table-pop! hash-table-pop!)
                  (%srfi-250-hash-table-cursor-first hash-table-cursor-first)
                  (%srfi-250-hash-table-cursor-last hash-table-cursor-last)
                  (%srfi-250-hash-table-cursor-next hash-table-cursor-next)
                  (%srfi-250-hash-table-cursor-previous hash-table-cursor-previous)
                  (%srfi-250-hash-table-cursor-key hash-table-cursor-key)
                  (%srfi-250-hash-table-cursor-value hash-table-cursor-value)
                  (%srfi-250-hash-table-cursor-key+value hash-table-cursor-key+value)
                  (%srfi-250-hash-table-cursor-value-set! hash-table-cursor-value-set!)
                  (%srfi-250-hash-table-cursor-at-end? hash-table-cursor-at-end?)
                  (%srfi-250-builtin-cursor %builtin-cursor)
                  (%srfi-250-stored-cursor %stored-cursor)))
  ;; Constructors
  (export make-hash-table hash-table hash-table-unfold alist->hash-table)
  ;; Predicates
  (export hash-table? hash-table-contains? hash-table-empty? hash-table-mutable?)
  ;; Accessors
  (export hash-table-ref hash-table-ref/default hash-table-comparator)
  ;; Mutators
  (export hash-table-add! hash-table-replace! hash-table-set! hash-table-delete!
          hash-table-intern! hash-table-update! hash-table-update!/default hash-table-pop!
          hash-table-clear!)
  ;; The whole hash table
  (export hash-table-size hash-table= hash-table-find hash-table-count
          hash-table-keys hash-table-values hash-table-entries)
  ;; Low-level iteration
  (export hash-table-cursor-first hash-table-cursor-last hash-table-cursor-for-key
          hash-table-cursor-next hash-table-cursor-previous hash-table-cursor-key
          hash-table-cursor-value hash-table-cursor-key+value hash-table-cursor-value-set!
          hash-table-cursor-at-end?)
  ;; Mapping and folding
  (export hash-table-map hash-table-map! hash-table-for-each hash-table-map->list
          hash-table-fold hash-table-fold-left hash-table-fold-right hash-table-prune!)
  ;; Copying and conversion
  (export hash-table-copy hash-table-empty-copy hash-table->alist)
  ;; Hash tables as sets
  (export hash-table-union! hash-table-intersection! hash-table-difference! hash-table-xor!)
  (include "125/core.scm" "250/250.scm"))
