;;; SRFI 126, R6RS-based hashtables: the procedures (src/srfi/scheme/srfi/srfi.126.sld; design.md
;;; D21, "Hash tables"), the ones whose arguments or results are not (srfi 125)'s, over its
;;; procedures and the primitives.

;; Never a key or a value of the program's: what a lookup gives for a key the table hasn't.
(define %none (list 'none))

;;; Constructors

;; The weakness the primitives take for one of SRFI 126's: 0 none, 1 weak keys, 2 weak values, 3
;; both. The ephemeral ones are an error: the JVM has no ephemerons, and a weak table standing in
;; would keep an entry whose value refers to its key (design.md D21).
(define (%weakness who weakness)
  (case weakness
    ((#f) 0)
    ((weak-key) 1)
    ((weak-value) 2)
    ((weak-key-and-value) 3)
    ((ephemeral-key ephemeral-value ephemeral-key-and-value)
     (error (string-append who ": ephemeral hashtables are not supported, as the JVM has no ephemerons; use "
                           "weak-" (substring (symbol->string weakness) 10 (string-length (symbol->string weakness)))
                           " instead")
            weakness))
    (else (error (string-append who ": not a weakness") weakness))))

;; The capacity: #f for none, else an exact non-negative integer.
(define (%capacity who capacity)
  (cond ((not capacity) 0)
        ((and (exact-integer? capacity) (>= capacity 0)) (min capacity 1048576))
        (else (error (string-append who ": not a capacity") capacity))))

;; %make's kind of table for an equivalence procedure: 0 to 4 for the built-in ones, 5 for another.
(define (%kind equiv)
  (cond ((eq? equiv eq?) 0)
        ((eq? equiv eqv?) 1)
        ((eq? equiv equal?) 2)
        ((eq? equiv string=?) 3)
        ((eq? equiv string-ci=?) 4)
        ((eq? equiv symbol=?) 0)
        (else 5)))

;; A new table of kind over equiv with hash (#f for none), and the optional capacity and weakness.
(define (%make-table who kind equiv hash args)
  (cond ((null? args) (%make kind equiv hash #f 0 0))
        ((null? (cdr args)) (%make kind equiv hash #f (%capacity who (car args)) 0))
        ((null? (cddr args))
         (%make kind equiv hash #f (%capacity who (car args)) (%weakness who (cadr args))))
        (else (error (string-append who ": too many arguments") args))))

(define (make-eq-hashtable . args)
  (%make-table "make-eq-hashtable" 0 eq? #f args))

(define (make-eqv-hashtable . args)
  (%make-table "make-eqv-hashtable" 1 eqv? #f args))

;; With #f and eq? or eqv?, the table make-eq-hashtable or make-eqv-hashtable makes. Of a pair of
;; hash functions, the first: SRFI 126 lets an implementation that uses one keep one.
(define (make-hashtable hash equiv . args)
  (cond ((and (not hash) (eq? equiv eq?)) (%make-table "make-hashtable" 0 eq? #f args))
        ((and (not hash) (eq? equiv eqv?)) (%make-table "make-hashtable" 1 eqv? #f args))
        (else
         (let ((hash (if (pair? hash) (car hash) hash)))
           (if (not (procedure? hash))
               (error "make-hashtable: not a hash function or a pair of them" hash))
           (if (not (procedure? equiv))
               (error "make-hashtable: not an equivalence procedure" equiv))
           (%make-table "make-hashtable" (%kind equiv) equiv hash args)))))

;; As SRFI 126 describes it: the entries set in the reverse of the list's order, so an earlier one
;; takes precedence.
(define (%alist->table make args)
  (let loop ((args args) (options '()))
    (if (null? (cdr args))
        (let ((ht (apply make (reverse options))))
          (for-each (lambda (entry) (hashtable-set! ht (car entry) (cdr entry)))
                    (reverse (car args)))
          ht)
        (loop (cdr args) (cons (car args) options)))))

(define (alist->eq-hashtable . args)
  (%alist->table make-eq-hashtable args))

(define (alist->eqv-hashtable . args)
  (%alist->table make-eqv-hashtable args))

(define (alist->hashtable hash equiv . args)
  (%alist->table (lambda options (apply make-hashtable hash equiv options)) args))

;; The symbol, checked when it expands (SRFI 126: "expand-time verification").
(define-syntax weakness
  (syntax-rules (weak-key weak-value weak-key-and-value ephemeral-key ephemeral-value ephemeral-key-and-value)
    ((_ weak-key) 'weak-key)
    ((_ weak-value) 'weak-value)
    ((_ weak-key-and-value) 'weak-key-and-value)
    ((_ ephemeral-key) 'ephemeral-key)
    ((_ ephemeral-value) 'ephemeral-value)
    ((_ ephemeral-key-and-value) 'ephemeral-key-and-value)))

;;; Procedures

(define hashtable-ref
  (case-lambda
    ((ht key)
     (let ((value (hash-table-ref/default ht key %none)))
       (if (eq? value %none)
           (error "hashtable-ref: the key is not in the hashtable" key)
           value)))
    ((ht key default) (hash-table-ref/default ht key default))))

(define (hashtable-lookup ht key)
  (let ((value (hash-table-ref/default ht key %none)))
    (if (eq? value %none)
        (values #f #f)
        (values value #t))))

;; The new value.
(define hashtable-update!
  (case-lambda
    ((ht key proc)
     (let ((value (hash-table-ref/default ht key %none)))
       (if (eq? value %none)
           (error "hashtable-update!: the key is not in the hashtable" key))
       (let ((new (proc value)))
         (hashtable-set! ht key new)
         new)))
    ((ht key proc default)
     (let ((new (proc (hash-table-ref/default ht key default))))
       (hashtable-set! ht key new)
       new))))

;; Immutable unless mutable is true; with the weakness given, else ht's.
(define hashtable-copy
  (case-lambda
    ((ht) (%copy ht #f #f))
    ((ht mutable) (%copy ht mutable #f))
    ((ht mutable weakness) (%copy ht mutable #f (%weakness "hashtable-copy" weakness)))))

(define hashtable-clear!
  (case-lambda
    ((ht) (%hash-table-clear! ht))
    ((ht capacity)
     (if capacity
         (%hash-table-clear! ht (%capacity "hashtable-clear!" capacity))
         (%hash-table-clear! ht)))))

;; A mutable table with ht's equivalence, hash function and weakness; capacity #t is ht's size.
(define hashtable-empty-copy
  (case-lambda
    ((ht) (%copy ht #t #t))
    ((ht capacity)
     (let ((copy (%copy ht #t #t)))
       (if (not (eq? capacity #t))
           (%hash-table-clear! copy (%capacity "hashtable-empty-copy" capacity)))
       copy))))

(define (hashtable-update-all! ht proc)
  (hash-table-map! proc ht))

(define (hashtable-prune! ht proc)
  (hash-table-prune! proc ht))

;; Source's values win: SRFI 126's merge! sets each of them in dest.
(define (hashtable-merge! dest source)
  (hash-table-for-each (lambda (key value) (hashtable-set! dest key value)) source)
  dest)

(define (hashtable-sum ht init proc)
  (hash-table-fold proc init ht))

(define (hashtable-map->lset ht proc)
  (hash-table-map->list proc ht))

;; The key, the value and #t of the first entry proc holds for, else #f #f #f.
(define (hashtable-find ht proc)
  (let ((found (hash-table-find (lambda (key value) (and (proc key value) (cons key value)))
                                ht
                                (lambda () #f))))
    (if found
        (values (car found) (cdr found) #t)
        (values #f #f #f))))

(define hashtable-inc!
  (case-lambda
    ((ht key) (hashtable-inc! ht key 1))
    ((ht key number) (hashtable-update! ht key (lambda (v) (+ v number)) 0))))

(define hashtable-dec!
  (case-lambda
    ((ht key) (hashtable-dec! ht key 1))
    ((ht key number) (hashtable-update! ht key (lambda (v) (- v number)) 0))))

;;; Inspection

;; #f for a table over eq? or eqv? made without one (SRFI 126); for one over another built-in
;; equivalence made without one, the hash that goes with it.
(define (hashtable-hash-function ht)
  (or (%hash-function ht)
      (let ((equiv (hashtable-equivalence-function ht)))
        (cond ((eq? equiv equal?) equal-hash)
              ((eq? equiv string=?) string-hash)
              ((eq? equiv string-ci=?) string-ci-hash)
              ((eq? equiv symbol=?) symbol-hash)
              (else #f)))))

(define (hashtable-weakness ht)
  (vector-ref #(#f weak-key weak-value weak-key-and-value) (%hashtable-weakness ht)))
