(import (scheme base) (scheme char) (scheme inexact) (scheme write) (srfi 125) (srfi 128))

;; M15-22: SRFI 125, Intermediate hash tables, which chibi-scheme has too, on tables over each
;; built-in equivalence and over procedures of the program's. A table's order is unspecified
;; (SRFI 125: "in an unspecified order"), so what is written of keys, values and entries is sorted,
;; and no hash value is written.
;;
;; Not compared: what SRFI 125 leaves to the implementation, where the two differ.
;; - Immutable tables: SRFI 125's hash-table and hash-table-copy return one "if the
;;   implementation supports immutable hash tables"; chibi's don't, ours do (design.md D21, "Hash
;;   tables"), so no table here is mutated after either made it.
;; - What hash-table-hash-function returns for a table made without a hash function, which "may
;;   return #f".
;; Nor where chibi-scheme 0.12 departs from SRFI 125 (design.md D19), which
;; tests/srfi-ours/125/kinds.scm checks of ours:
;; - Its hash-table-delete! with several keys deletes none of them, and returns no count. SRFI
;;   125: "Deletes any association to each key in hash-table and returns the number of keys that
;;   had associations."
;; - Its string-ci-hash folds only ASCII letters, so a table over string-ci=? misses "Λ" after
;;   "λ" was added, which string-ci=? calls the same. SRFI 128, whose constraints SRFI 125's hash
;;   functions follow: a hash function "returns the same value on two objects if the equality
;;   predicate says they are the same".
;; - Its alist->hash-table gives a key the value of its last association in the list, and over
;;   string-ci=? without a hash function, makes a table that tells "a" from "A". SRFI 125:
;;   "Associations earlier in the list take precedence over those that come later", and a
;;   string-ci=? table's hash function is the implementation's to provide.
;; - Its make-hash-table takes an equality predicate it has no hash function for, with none
;;   given. SRFI 125: "if any unknown equality predicate is provided without a hash function, an
;;   error should be signaled".
(define (show . xs) (write xs) (newline))

(define (error-raised? thunk)
  (guard (e (#t #t)) (thunk) #f))

;; A sort of written forms, for keys and values of any type.
(define (written x) (let ((p (open-output-string))) (write x p) (get-output-string p)))
(define (insert x sorted)
  (cond ((null? sorted) (list x))
        ((string<? (written x) (written (car sorted))) (cons x sorted))
        (else (cons (car sorted) (insert x (cdr sorted))))))
(define (sorted xs) (let loop ((xs xs) (out '())) (if (null? xs) out (loop (cdr xs) (insert (car xs) out)))))

(define (contents ht) (sorted (hash-table->alist ht)))

(define (exercise name ht keys twin fresh)
  (for-each (lambda (k i) (hash-table-set! ht k i)) keys (list 0 1 2 3 4 5))
  (show name 'size (hash-table-size ht) (hash-table-empty? ht))
  (show name 'ref (map (lambda (k) (hash-table-ref ht (twin k))) keys)
        (map (lambda (k) (hash-table-ref/default ht (twin k) 'no)) keys)
        (hash-table-ref ht (twin (car keys)) (lambda () 'failed) (lambda (v) (list 'found v)))
        (hash-table-ref/default ht (fresh 'zz) 'missing)
        (hash-table-ref ht (fresh 'zz) (lambda () 'failed)))
  (show name 'contains (map (lambda (k) (hash-table-contains? ht (twin k))) keys)
        (hash-table-exists? ht (twin (cadr keys))))
  (show name 'keys (sorted (hash-table-keys ht)) (sorted (hash-table-values ht)))
  (show name 'entries (call-with-values (lambda () (hash-table-entries ht))
                        (lambda (ks vs) (sorted (map cons ks vs)))))
  (hash-table-update! ht (twin (car keys)) (lambda (v) (+ v 10)))
  (hash-table-update! ht (fresh 'new) (lambda (v) (+ v 1)) (lambda () 100))
  (hash-table-update!/default ht (twin (cadr keys)) (lambda (v) (* v 7)) 0)
  (hash-table-update!/default ht (fresh 'other) (lambda (v) (cons v v)) 'x)
  (show name 'updated (contents ht))
  (show name 'intern (hash-table-intern! ht (twin (car keys)) (lambda () 'no))
        (hash-table-intern! ht (fresh 'interned) (lambda () 'yes)))
  (hash-table-delete! ht (twin (car keys)))
  (hash-table-delete! ht (fresh 'zz))
  (hash-table-delete! ht (twin (cadr keys)))
  (show name 'delete (contents ht))
  (show name 'fold (sorted (hash-table-fold (lambda (k v acc) (cons k acc)) '() ht))
        (hash-table-count (lambda (k v) (number? v)) ht)
        (sorted (hash-table-map->list (lambda (k v) (list v k)) ht))
        (hash-table-find (lambda (k v) (and (eqv? v 4) (list k v))) ht (lambda () 'none))
        (hash-table-find (lambda (k v) #f) ht (lambda () 'none)))
  (let ((seen '()))
    (hash-table-for-each (lambda (k v) (set! seen (cons k seen))) ht)
    (hash-table-walk ht (lambda (k v) (set! seen (cons v seen))))
    (show name 'for-each (sorted seen)))
  (hash-table-map! (lambda (k v) (if (number? v) (- v) v)) ht)
  (show name 'map! (contents ht))
  (hash-table-prune! (lambda (k v) (and (number? v) (< v -3))) ht)
  (show name 'prune! (contents ht))
  (let ((copy (hash-table-copy ht #t)) (empty (hash-table-empty-copy ht)))
    (show name 'copy (contents copy) (hash-table=? (make-default-comparator) ht copy)
          (hash-table-size empty) (hash-table-mutable? copy) (hash-table-mutable? empty))
    (hash-table-set! empty (twin (car keys)) 'only)
    (show name 'empty-copy (contents empty))
    (hash-table-set! copy (fresh 'zz) 1)
    (show name '=? (hash-table=? (make-default-comparator) ht copy) (hash-table=? (make-default-comparator) copy ht)))
  (let-values (((k v) (hash-table-pop! ht)))
    (show name 'pop! (hash-table-contains? ht k) (hash-table-size ht)))
  (hash-table-clear! ht)
  (show name 'clear! (hash-table-size ht) (hash-table->alist ht)))

(define symbols '(a b c d e f))
(define numbers '(1 1.5 1/2 100000000000000000000 #\x #f))
(define structures (list "a" '(1 2) (vector 1 "x") 'b 2 '()))
(define strings '("a" "B" "ab" "" "Hello" "xyz"))
(define (copy x) (cond ((string? x) (string-copy x)) ((pair? x) (list-copy x)) ((vector? x) (vector-copy x)) (else x)))
;; A key no list above has, from a symbol.
(define (fresh-symbol s) s)
(define (fresh-string s) (symbol->string s))
(define (fresh-number s) (+ 100 (string-length (symbol->string s))))

(exercise 'eq (make-hash-table eq?) symbols values fresh-symbol)
(exercise 'eq-comparator (make-hash-table (make-eq-comparator)) symbols values fresh-symbol)
(exercise 'eqv (make-hash-table eqv?) numbers values fresh-symbol)
(exercise 'eqv-comparator (make-hash-table (make-eqv-comparator)) numbers values fresh-symbol)
(exercise 'equal (make-hash-table equal?) structures copy fresh-symbol)
(exercise 'equal-comparator (make-hash-table (make-equal-comparator)) structures copy fresh-symbol)
(exercise 'string (make-hash-table string=?) strings copy fresh-string)
(exercise 'string-ci (make-hash-table string-ci=? string-ci-hash) strings string-upcase fresh-string)
(exercise 'default (make-hash-table (make-default-comparator)) structures copy fresh-symbol)
(exercise 'user-equal (make-hash-table (make-comparator (lambda (x) #t) (lambda (a b) (equal? a b)) #f default-hash))
          structures copy fresh-symbol)
(exercise 'user-string-ci (make-hash-table (lambda (a b) (string-ci=? a b)) string-ci-hash) strings string-downcase fresh-string)
(exercise 'numbers (make-hash-table = (lambda (x . bound) (exact (abs (round x))))) '(1 2 3 4 5 6) inexact fresh-number)

;; Constructors.
(show 'alist (contents (alist->hash-table '((a . 1) (b . 2)) (make-eq-comparator)))
      (contents (alist->hash-table '(("a" . 1) ("b" . 2)) string-ci=? string-ci-hash)))
(show 'hash-table (contents (hash-table (make-default-comparator) 'a 1 "b" 2 3 'c)))
(show 'unfold (contents (hash-table-unfold (lambda (i) (= i 5)) (lambda (i) (values i (* i i))) (lambda (i) (+ i 1)) 0
                                           (make-eqv-comparator) 'ignored 10)))
(let ((ht (make-hash-table eq?)))
  (hash-table-set! ht 'a 1 'b 2 'a 3)
  (show 'set!-left-to-right (contents ht)))

;; As sets.
(define (abc) (alist->hash-table '((a . 1) (b . 2) (c . 3)) eq?))
(define (bcd) (alist->hash-table '((b . 20) (c . 30) (d . 40)) eq?))
(show 'union (contents (hash-table-union! (abc) (bcd))) (contents (hash-table-merge! (abc) (bcd))))
(show 'intersection (contents (hash-table-intersection! (abc) (bcd))))
(show 'difference (contents (hash-table-difference! (abc) (bcd))))
(show 'xor (contents (hash-table-xor! (abc) (bcd))))
(show 'map (contents (hash-table-map (lambda (v) (* v v)) (make-eq-comparator) (abc))))

;; Reflection and the deprecated hash functions.
(let ((ht (make-hash-table equal?)))
  (show 'reflection (eq? (hash-table-equivalence-function ht) equal?) (hash-table? ht) (hash-table? '#())
        (hash-table? (make-default-comparator))))
(show 'hashes (= (hash '(1 "a")) (hash (list 1 (string #\a)))) (exact-integer? (hash 'x))
      (= (string-ci-hash "aBc") (string-ci-hash "AbC")) (exact-integer? (string-hash "x"))
      (let ((x (list 1))) (= (hash-by-identity x) (hash-by-identity x)))
      (< (hash '(1 2) 10) 10))

;; Errors.
(show 'errors
      (error-raised? (lambda () (hash-table-ref (make-hash-table eq?) 'a)))
      (error-raised? (lambda () (hash-table-pop! (make-hash-table eq?)))))
