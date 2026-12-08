;;; The hash tables' core (design.md D21, "Hash tables"): reading and changing a key's entry in a
;;; table of any kind, which (srfi 125) and (srfi 250) include (125/125.scm, 250/250.scm), each
;;; importing the primitives it calls under the names below.
;;;
;;; A table is a Java value. One over a built-in equivalence (eq?, eqv?, equal?, string=?,
;;; string-ci=?, symbol=?) is read and changed by primitives that call nothing. One over any other
;;; equality predicate keeps its entries in Java too, but Scheme calls its type test, its hash
;;; function and its equality predicate: %candidates lists the keys stored under a key's hash, the
;;; equality picks the stored key that is the same as the key, if one is, and the %stored-
;;; primitives read, set or delete that key's entry (AGENTS.md rule 1).

;; Never a key or a value of the program's: what a lookup gives for a key the table hasn't.
(define %none (list 'none))

;; %make's kind of table for an equality predicate: 0 to 4 for the built-in ones, 5 for another.
(define (%kind equality)
  (cond ((eq? equality eq?) 0)
        ((eq? equality eqv?) 1)
        ((eq? equality equal?) 2)
        ((eq? equality string=?) 3)
        ((eq? equality string-ci=?) 4)
        ((eq? equality symbol=?) 0)
        (else 5)))

;; The hash of key in ht, a table over another equality, after its type test.
(define (%hash ht key)
  (let ((type-test (%type-test ht)))
    (if (and type-test (not (type-test key)))
        (error "hash table: the key is not of the type of the table's comparator" key))
    ((%hash-function ht) key)))

;; The stored key the equality calls the same as key, whose hash is h, or %none.
(define (%stored ht key h)
  (let ((same? (%equality ht)))
    (let loop ((keys (%candidates ht h)))
      (cond ((null? keys) %none)
            ((same? key (car keys)) (car keys))
            (else (loop (cdr keys)))))))

;; The value of key in ht, or default.
(define (%ref ht key default)
  (if (%user? ht)
      (let* ((h (%hash ht key))
             (stored (%stored ht key h)))
        (if (eq? stored %none) default (%stored-ref ht stored h default)))
      (%builtin-ref ht key default)))

(define (%set! ht key value)
  (if (%user? ht)
      (let* ((h (%hash ht key))
             (stored (%stored ht key h)))
        (%stored-set! ht (if (eq? stored %none) key stored) h value))
      (%builtin-set! ht key value)))

;; Associates value with key if it has no association; whether it had none. One lookup, not
;; hash-table-contains? and then %set!'s.
(define (%add! ht key value)
  (if (%user? ht)
      (let* ((h (%hash ht key))
             (stored (%stored ht key h)))
        (and (eq? stored %none)
             (begin (%stored-set! ht key h value) #t)))
      (%builtin-add! ht key value)))

;; Whether key had an association, which is deleted.
(define (%delete! ht key)
  (if (%user? ht)
      (let* ((h (%hash ht key))
             (stored (%stored ht key h)))
        ;; With no stored key, the primitive still checks that ht is mutable.
        (%stored-delete! ht (if (eq? stored %none) key stored) h))
      (%builtin-delete! ht key)))
