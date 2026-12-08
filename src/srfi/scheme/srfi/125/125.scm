;;; SRFI 125, Intermediate hash tables: the procedures (src/srfi/scheme/srfi/srfi.125.sld; design.md
;;; D21, "Hash tables"), over the core that reads and changes a key's entry (125/core.scm, which the
;;; library includes first).
;;;
;;; The procedures that take procedures walk a snapshot, a fresh vector of the entries, each key
;;; followed by its value: a procedure that changes the table it walks (an error, SRFI 125) changes
;;; nothing of the walk, and a continuation captured in a walk and resumed walks the rest of the
;;; same snapshot.

;;; Making tables

;; The capacity and the weakness among make-hash-table's other arguments, which are
;; implementation-dependent: a non-negative exact integer is the initial capacity; thread-safe holds
;; (a context runs one thread); weak-keys and weak-values make a weak table, as SRFI 126's weakness
;; does (0 strong, 1 weak keys, 2 weak values, 3 both); an ephemeral option is an error, as the JVM
;; has no ephemerons; anything else means nothing (SRFI 125's own test passes 'random-argument and
;; "ignored3").
(define (%options who args)
  (let loop ((args args) (capacity 0) (weakness 0))
    (cond ((null? args) (values capacity weakness))
          ((and (exact-integer? (car args)) (>= (car args) 0))
           (loop (cdr args) (min (car args) 1048576) weakness))
          ((eq? (car args) 'weak-keys)
           (loop (cdr args) capacity (if (odd? weakness) weakness (+ weakness 1))))
          ((eq? (car args) 'weak-values)
           (loop (cdr args) capacity (if (>= weakness 2) weakness (+ weakness 2))))
          ((memq (car args) '(ephemeral-keys ephemeral-values))
           (error (string-append who ": ephemeral hash tables are not supported, as the JVM has no ephemerons; use "
                                 (if (eq? (car args) 'ephemeral-keys) "weak-keys" "weak-values")
                                 " instead")
                  (car args)))
          (else (loop (cdr args) capacity weakness)))))

;; A new table over equality, with hash (#f for none) and type-test (#f for none).
(define (%new who equality hash type-test args)
  (if (not (procedure? equality))
      (error (string-append who ": not a comparator or an equality predicate") equality))
  (let ((kind (%kind equality)))
    (if (and (= kind 5) (not hash))
        (error (string-append who ": no hash function for this equality predicate") equality))
    (let-values (((capacity weakness) (%options who args)))
      (%make kind equality hash (and (= kind 5) type-test) capacity weakness))))

;; A new table from make-hash-table's arguments: a comparator, or an equality predicate and maybe
;; a hash function (SRFI 69's, deprecated), then the other arguments.
(define (%new-from who comparator/equality args)
  (cond ((comparator? comparator/equality)
         (let ((equality (comparator-equality-predicate comparator/equality)))
           (if (and (= (%kind equality) 5) (not (comparator-hashable? comparator/equality)))
               (error (string-append who ": the comparator has no hash function") comparator/equality))
           (%new who equality (comparator-hash-function comparator/equality)
                 (comparator-type-test-predicate comparator/equality) args)))
        ((and (pair? args) (procedure? (car args)))
         (%new who comparator/equality (car args) #f (cdr args)))
        (else (%new who comparator/equality #f #f args))))

(define (make-hash-table comparator/equality . args)
  (%new-from "make-hash-table" comparator/equality args))

;; An immutable table (SRFI 125: "if the implementation supports immutable hash tables"); the same
;; key twice is an error.
(define (hash-table comparator . args)
  (let ((ht (%new-from "hash-table" comparator '())))
    (let loop ((kvs args))
      (cond ((null? kvs) (%copy ht #f #f))
            ((null? (cdr kvs)) (error "hash-table: a key without a value" (car kvs)))
            ((%add! ht (car kvs) (cadr kvs)) (loop (cddr kvs)))
            (else (error "hash-table: the same key twice" (car kvs)))))))

(define (hash-table-unfold stop? mapper successor seed comparator . args)
  (let ((ht (%new-from "hash-table-unfold" comparator args)))
    (let loop ((seed seed))
      (if (stop? seed)
          ht
          (call-with-values (lambda () (mapper seed))
            (lambda (key value)
              (%set! ht key value)
              (loop (successor seed))))))))

;; An association earlier in the list takes precedence over a later one, and the table's order is
;; the list's.
(define (alist->hash-table alist comparator/equality . args)
  (let ((ht (%new-from "alist->hash-table" comparator/equality args)))
    (for-each (lambda (entry) (%add! ht (car entry) (cdr entry))) alist)
    ht))

;;; Predicates and accessors

(define (hash-table-contains? ht key)
  (not (eq? (%ref ht key %none) %none)))

(define (hash-table-exists? ht key)
  (hash-table-contains? ht key))

(define (hash-table-empty? ht)
  (= 0 (hash-table-size ht)))

;; Both tables' equality predicates are one, else it is an error (SRFI 125).
(define (hash-table=? value-comparator ht1 ht2)
  (let ((same? (comparator-equality-predicate value-comparator)))
    (and (= (hash-table-size ht1) (hash-table-size ht2))
         (let ((entries (%entries ht1)))
           (let loop ((i 0))
             (or (= i (vector-length entries))
                 (let ((value (%ref ht2 (vector-ref entries i) %none)))
                   (and (not (eq? value %none))
                        (same? (vector-ref entries (+ i 1)) value)
                        (loop (+ i 2))))))))))

;; One call of %ref, not one an arm of a case-lambda: the compiler inlines a call of the table's
;; procedures into each, so one is a third of the code to compile.
(define (%ref/failure ht key failure success)
  (let ((value (%ref ht key %none)))
    (cond ((not (eq? value %none)) (if success (success value) value))
          (failure (failure))
          (else (error "hash-table-ref: the key is not in the hash table" key)))))

;; failure and success, or #f for each one not given.
(define (%failure+success who rest)
  (cond ((null? rest) (values #f #f))
        ((null? (cdr rest)) (values (car rest) #f))
        ((null? (cddr rest)) (values (car rest) (cadr rest)))
        (else (error (string-append who ": too many arguments") rest))))

(define (hash-table-ref ht key . rest)
  (let-values (((failure success) (%failure+success "hash-table-ref" rest)))
    (%ref/failure ht key failure success)))

(define (hash-table-ref/default ht key default)
  (%ref ht key default))

;;; Mutators

;; A key without a value is an error before anything changes (SRFI 250's test asks it of the same
;; procedure, which (srfi 250) re-exports).
(define hash-table-set!
  (case-lambda
    ((ht key value) (%set! ht key value))
    ((ht . args)
     (if (not (hash-table? ht))
         (error "hash-table-set!: not a hash table" ht))
     (if (odd? (length args))
         (error "hash-table-set!: a key without a value" (list-ref args (- (length args) 1))))
     (let loop ((args args))
       (if (pair? args)
           (begin (%set! ht (car args) (cadr args))
                  (loop (cddr args))))))))

;; The number of keys that had associations.
(define (hash-table-delete! ht . keys)
  (if (not (hash-table? ht))
      (error "hash-table-delete!: not a hash table" ht))
  (let loop ((keys keys) (n 0))
    (if (null? keys)
        n
        (loop (cdr keys) (if (%delete! ht (car keys)) (+ n 1) n)))))

(define (hash-table-intern! ht key failure)
  (let ((value (%ref ht key %none)))
    (if (eq? value %none)
        (let ((value (failure)))
          (%set! ht key value)
          value)
        value)))

(define (hash-table-update! ht key updater . rest)
  (let-values (((failure success) (%failure+success "hash-table-update!" rest)))
    (%set! ht key (updater (%ref/failure ht key failure success)))))

(define (hash-table-update!/default ht key updater default)
  (%set! ht key (updater (%ref ht key default))))

;;; The whole table

(define (hash-table-entries ht)
  (let ((entries (%entries ht)))
    (let loop ((i (- (vector-length entries) 2)) (keys '()) (values* '()))
      (if (< i 0)
          (values keys values*)
          (loop (- i 2)
                (cons (vector-ref entries i) keys)
                (cons (vector-ref entries (+ i 1)) values*))))))

(define (hash-table-find proc ht failure)
  (let ((entries (%entries ht)))
    (let loop ((i 0))
      (if (= i (vector-length entries))
          (failure)
          (or (proc (vector-ref entries i) (vector-ref entries (+ i 1)))
              (loop (+ i 2)))))))

(define (hash-table-count pred ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0) (n 0))
      (if (= i (vector-length entries))
          n
          (loop (+ i 2) (if (pred (vector-ref entries i) (vector-ref entries (+ i 1))) (+ n 1) n))))))

;;; Mapping and folding

(define (hash-table-map proc comparator ht)
  (let ((result (make-hash-table comparator))
        (entries (%entries ht)))
    (let loop ((i 0))
      (if (= i (vector-length entries))
          result
          (begin (%set! result (vector-ref entries i) (proc (vector-ref entries (+ i 1))))
                 (loop (+ i 2)))))))

(define (hash-table-for-each proc ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (begin (proc (vector-ref entries i) (vector-ref entries (+ i 1)))
                 (loop (+ i 2)))))))

(define (hash-table-walk ht proc)
  (hash-table-for-each proc ht))

(define (hash-table-map! proc ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (%set! ht key (proc key (vector-ref entries (+ i 1))))
            (loop (+ i 2)))))))

;; In the table's order.
(define (hash-table-map->list proc ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0) (out '()))
      (if (= i (vector-length entries))
          (reverse out)
          (loop (+ i 2) (cons (proc (vector-ref entries i) (vector-ref entries (+ i 1))) out))))))

;; (hash-table-fold proc seed ht), or SRFI 69's (hash-table-fold ht proc seed), deprecated.
(define (hash-table-fold a b c)
  (let-values (((proc seed ht) (if (hash-table? a) (values b c a) (values a b c))))
    (let ((entries (%entries ht)))
      (let loop ((i 0) (acc seed))
        (if (= i (vector-length entries))
            acc
            (loop (+ i 2) (proc (vector-ref entries i) (vector-ref entries (+ i 1)) acc)))))))

(define (hash-table-prune! proc ht)
  (let ((entries (%entries ht)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (if (proc key (vector-ref entries (+ i 1)))
                (%delete! ht key))
            (loop (+ i 2)))))))

;;; Copying

;; Immutable unless mutable? is true (SRFI 125).
(define hash-table-copy
  (case-lambda
    ((ht) (%copy ht #f #f))
    ((ht mutable?) (%copy ht mutable? #f))))

(define (hash-table-empty-copy ht)
  (%copy ht #t #t))

;;; Tables as sets

(define (hash-table-union! ht1 ht2)
  (let ((entries (%entries ht2)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (%add! ht1 key (vector-ref entries (+ i 1)))
            (loop (+ i 2))))))
  ht1)

(define (hash-table-merge! ht1 ht2)
  (hash-table-union! ht1 ht2))

(define (hash-table-intersection! ht1 ht2)
  (let ((entries (%entries ht1)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (if (not (hash-table-contains? ht2 key))
                (%delete! ht1 key))
            (loop (+ i 2))))))
  ht1)

(define (hash-table-difference! ht1 ht2)
  (let ((entries (%entries ht1)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (if (hash-table-contains? ht2 key)
                (%delete! ht1 key))
            (loop (+ i 2))))))
  ht1)

(define (hash-table-xor! ht1 ht2)
  (let ((entries (%entries ht2)))
    (let loop ((i 0))
      (if (< i (vector-length entries))
          (let ((key (vector-ref entries i)))
            (if (hash-table-contains? ht1 key)
                (%delete! ht1 key)
                (%set! ht1 key (vector-ref entries (+ i 1))))
            (loop (+ i 2))))))
  ht1)

;;; Reflection, deprecated

(define (hash-table-equivalence-function ht)
  (%equality ht))

;; The hash function the table was made with, else one that goes with its built-in equivalence.
(define (hash-table-hash-function ht)
  (or (%hash-function ht)
      (let ((equality (%equality ht)))
        (cond ((eq? equality eqv?) %eqv-hash)
              ((eq? equality equal?) %equal-hash)
              ((eq? equality string=?) string-hash)
              ((eq? equality string-ci=?) string-ci-hash)
              (else hash-by-identity)))))
