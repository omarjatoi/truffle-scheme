;; SRFI 125, Intermediate hash tables (design.md D21, "Hash tables"; docs/srfi.md; plan.md
;; M15-22): ours, not the sample implementation, which is built on SRFI 126's hashtables. Every
;; table is one Java value (SHashTable), the same for (srfi 126) and (srfi 250) (M15-23); one over
;; eq?, eqv?, equal?, string=?, string-ci=? or symbol=? hashes and compares its keys in Java
;; (SrfiHashPrimitives), and 125/core.scm calls the hash function and equality predicate of one
;; over any other (AGENTS.md rule 1). make-hash-table's weak-keys and weak-values make a weak
;; table, as SRFI 126's weakness does.
;;
;; The deprecated hash functions are (srfi 128)'s, which take SRFI 69's optional bound (SRFI 125
;; says they "should ignore" it): hash is default-hash, string-hash and string-ci-hash are 128's,
;; so importing (srfi 128) too imports them once; hash-by-identity is eq?'s hash.
(define-library (srfi 125)
  (import (scheme base)
          (scheme case-lambda)
          (scheme char)
          (only (srfi 128)
                comparator? comparator-hashable? comparator-type-test-predicate
                comparator-equality-predicate comparator-hash-function
                default-hash string-hash string-ci-hash)
          (rename (only (r7rs %primitives)
                        %srfi-125-make %srfi-125-hash-table? %srfi-125-user? %srfi-125-builtin-ref
                        %srfi-125-builtin-set! %srfi-125-builtin-add! %srfi-125-builtin-delete!
                        %srfi-125-candidates %srfi-125-stored-ref %srfi-125-stored-set!
                        %srfi-125-stored-delete! %srfi-125-hash-table-size
                        %srfi-125-hash-table-mutable? %srfi-125-hash-table-clear! %srfi-125-copy
                        %srfi-125-entries %srfi-125-hash-table-keys %srfi-125-hash-table-values
                        %srfi-125-hash-table->alist %srfi-125-hash-table-pop! %srfi-125-equality
                        %srfi-125-hash-function %srfi-125-type-test %srfi-125-hash-by-identity
                        %srfi-125-eqv-hash %srfi-125-equal-hash)
                  (%srfi-125-make %make)
                  (%srfi-125-hash-table? hash-table?)
                  (%srfi-125-user? %user?)
                  (%srfi-125-builtin-ref %builtin-ref)
                  (%srfi-125-builtin-set! %builtin-set!)
                  (%srfi-125-builtin-add! %builtin-add!)
                  (%srfi-125-builtin-delete! %builtin-delete!)
                  (%srfi-125-candidates %candidates)
                  (%srfi-125-stored-ref %stored-ref)
                  (%srfi-125-stored-set! %stored-set!)
                  (%srfi-125-stored-delete! %stored-delete!)
                  (%srfi-125-hash-table-size hash-table-size)
                  (%srfi-125-hash-table-mutable? hash-table-mutable?)
                  (%srfi-125-hash-table-clear! hash-table-clear!)
                  (%srfi-125-copy %copy)
                  (%srfi-125-entries %entries)
                  (%srfi-125-hash-table-keys hash-table-keys)
                  (%srfi-125-hash-table-values hash-table-values)
                  (%srfi-125-hash-table->alist hash-table->alist)
                  (%srfi-125-hash-table-pop! hash-table-pop!)
                  (%srfi-125-equality %equality)
                  (%srfi-125-hash-function %hash-function)
                  (%srfi-125-type-test %type-test)
                  (%srfi-125-hash-by-identity hash-by-identity)
                  (%srfi-125-eqv-hash %eqv-hash)
                  (%srfi-125-equal-hash %equal-hash)))
  (export make-hash-table hash-table hash-table-unfold alist->hash-table)
  (export hash-table? hash-table-contains? hash-table-empty? hash-table=? hash-table-mutable?)
  (export hash-table-ref hash-table-ref/default)
  (export hash-table-set! hash-table-delete! hash-table-intern! hash-table-update!
          hash-table-update!/default hash-table-pop! hash-table-clear!)
  (export hash-table-size hash-table-keys hash-table-values hash-table-entries
          hash-table-find hash-table-count)
  (export hash-table-map hash-table-for-each hash-table-map! hash-table-map->list
          hash-table-fold hash-table-prune!)
  (export hash-table-copy hash-table-empty-copy hash-table->alist)
  (export hash-table-union! hash-table-intersection! hash-table-difference! hash-table-xor!)
  ;; Deprecated, for SRFI 69's programs
  (export (rename default-hash hash) string-hash string-ci-hash hash-by-identity
          hash-table-equivalence-function hash-table-hash-function
          hash-table-exists? hash-table-walk hash-table-merge!)
  (include "125/core.scm" "125/125.scm"))
