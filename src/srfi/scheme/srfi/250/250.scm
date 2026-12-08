;;; SRFI 250, Insertion-ordered hash tables: the procedures SRFI 250 defines otherwise than SRFI 125
;;; (src/srfi/scheme/srfi/srfi.250.sld; design.md D21, "Hash tables"), over the core that reads and
;;; changes a key's entry (125/core.scm, which the library includes first). The procedures that take
;;; procedures walk a snapshot of the entries, as (srfi 125)'s do.

;;; Constructors

;; A new table over comparator, a hash comparator (SRFI 250: "It is an assertion violation if
;; comparator is not a hash comparator"), with room for about capacity entries.
(define (%new who comparator capacity)
  (if (not (and (comparator? comparator) (comparator-hashable? comparator)))
      (error (string-append who ": not a hash comparator") comparator))
  (if (not (and (exact-integer? capacity) (>= capacity 0)))
      (error (string-append who ": not a capacity") capacity))
  (let* ((equality (comparator-equality-predicate comparator))
         (kind (%kind equality)))
    (%make kind equality (comparator-hash-function comparator)
           (and (= kind 5) (comparator-type-test-predicate comparator))
           (min capacity 1048576) 0)))

(define make-hash-table
  (case-lambda
    ((comparator) (%new "make-hash-table" comparator 0))
    ((comparator capacity) (%new "make-hash-table" comparator capacity))))

;; Checks that the arguments after the table are keys and values, before anything changes.
(define (%pairs who args)
  (if (odd? (length args))
      (error (string-append who ": a key without a value") args)))

;; A mutable table, unlike SRFI 125's; the same key twice is an error.
(define (hash-table comparator . args)
  (%pairs "hash-table" args)
  (let ((ht (%new "hash-table" comparator 0)))
    (let loop ((kvs args))
      (cond ((null? kvs) ht)
            ((%add! ht (car kvs) (cadr kvs)) (loop (cddr kvs)))
            (else (error "hash-table: the same key twice" (car kvs)))))))

(define (hash-table-unfold stop? mapper successor seed comparator . capacity)
  (let ((ht (%new "hash-table-unfold" comparator (if (pair? capacity) (car capacity) 0))))
    (let loop ((seed seed))
      (if (stop? seed)
          ht
          (call-with-values (lambda () (mapper seed))
            (lambda (key value)
              (%set! ht key value)
              (loop (successor seed))))))))

;; The entries in the reverse of the list's order, an earlier one taking precedence (SRFI 250).
(define (alist->hash-table alist comparator . capacity)
  (let ((ht (%new "alist->hash-table" comparator (if (pair? capacity) (car capacity) 0))))
    (for-each (lambda (entry) (%set! ht (car entry) (cdr entry))) (reverse alist))
    ht))

;;; Accessors

;; A comparator of the table's equality, its hash function (or the one that goes with its
;; equivalence) and its type test, where Scheme calls one.
(define (hash-table-comparator ht)
  (make-comparator (or (%type-test ht) #t) (%equality ht) #f (%hash-function-or-default ht)))

;;; Mutators

;; Each key new: an error on one the table has, or one given twice.
(define (hash-table-add! ht . args)
  (%pairs "hash-table-add!" args)
  (let loop ((kvs args))
    (cond ((null? kvs))
          ((%add! ht (car kvs) (cadr kvs)) (loop (cddr kvs)))
          (else (error "hash-table-add!: the key is in the hash table already" (car kvs))))))

;; Each key one the table has: an error on another.
(define (hash-table-replace! ht . args)
  (%pairs "hash-table-replace!" args)
  (let loop ((kvs args))
    (cond ((null? kvs))
          ((eq? (%ref ht (car kvs) %none) %none)
           (error "hash-table-replace!: the key is not in the hash table" (car kvs)))
          (else (%set! ht (car kvs) (cadr kvs))
                (loop (cddr kvs))))))

;; An error on an immutable table, even when it has the key (SRFI 250).
(define (hash-table-intern! ht key failure)
  (if (not (hash-table-mutable? ht))
      (error "hash-table-intern!: the hash table is immutable" ht))
  (%intern! ht key failure))

;;; The whole hash table

;; Whether both tables have the same keys, with values same? calls the same, called with ht1's
;; value first.
(define (hash-table= same? ht1 ht2)
  (and (= (hash-table-size ht1) (hash-table-size ht2))
       (let ((entries (%entries ht1)))
         (let loop ((i 0))
           (or (= i (vector-length entries))
               (let ((value (%ref ht2 (vector-ref entries i) %none)))
                 (and (not (eq? value %none))
                      (same? (vector-ref entries (+ i 1)) value)
                      (loop (+ i 2)))))))))

;;; Low-level iteration

;; The cursor of key's entry, or the end.
(define (hash-table-cursor-for-key ht key)
  (if (%user? ht)
      (let* ((h (%hash ht key))
             (stored (%stored ht key h)))
        (if (eq? stored %none) -1 (%stored-cursor ht stored h)))
      (%builtin-cursor ht key)))

;;; Mapping and folding

;; A new mutable table over ht's equivalence, of its keys, in its order, and proc's values.
(define (hash-table-map proc ht)
  (let ((result (hash-table-empty-copy ht))
        (entries (%entries ht)))
    (let loop ((i 0))
      (if (= i (vector-length entries))
          result
          (let ((key (vector-ref entries i)))
            (%set! result key (proc key (vector-ref entries (+ i 1))))
            (loop (+ i 2)))))))

(define (hash-table-map! proc ht)
  (%map! proc ht)
  ht)

;; proc called with the accumulated value, a key and its value, oldest entry first.
(define (hash-table-fold-left proc seed ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0) (acc seed))
      (if (= i (vector-length entries))
          acc
          (loop (+ i 2) (proc acc (vector-ref entries i) (vector-ref entries (+ i 1))))))))

;; proc called with a key, its value and the accumulated value, newest entry first.
(define (hash-table-fold-right proc seed ht)
  (let ((entries (%entries ht)))
    (let loop ((i (- (vector-length entries) 2)) (acc seed))
      (if (< i 0)
          acc
          (loop (- i 2) (proc (vector-ref entries i) (vector-ref entries (+ i 1)) acc))))))

;; The number of entries deleted; an error on an immutable table, even if proc deletes none.
(define (hash-table-prune! proc ht)
  (if (not (hash-table-mutable? ht))
      (error "hash-table-prune!: the hash table is immutable" ht))
  (let ((entries (%entries ht)))
    (let loop ((i 0) (n 0))
      (if (= i (vector-length entries))
          n
          (let ((key (vector-ref entries i)))
            (if (proc key (vector-ref entries (+ i 1)))
                (begin (%delete! ht key)
                       (loop (+ i 2) (+ n 1)))
                (loop (+ i 2) n)))))))
