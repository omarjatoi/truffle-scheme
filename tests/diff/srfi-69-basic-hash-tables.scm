(import (scheme base) (scheme char) (scheme write) (srfi 69))

;; M15-22: SRFI 69, Basic hash tables, which chibi-scheme has too: (srfi 69) is (srfi 125)'s
;; procedures, with SRFI 69's make-hash-table, alist->hash-table and hash-table-copy (design.md
;; D21, "Hash tables"). A table's order is unspecified (SRFI 69: "the order of the elements is
;; unspecified"), so what is written of keys, values and entries is sorted, and no hash value is
;; written.
(define (show . xs) (write xs) (newline))

(define (written x) (let ((p (open-output-string))) (write x p) (get-output-string p)))
(define (insert x sorted)
  (cond ((null? sorted) (list x))
        ((string<? (written x) (written (car sorted))) (cons x sorted))
        (else (cons (car sorted) (insert x (cdr sorted))))))
(define (sorted xs) (let loop ((xs xs) (out '())) (if (null? xs) out (loop (cdr xs) (insert (car xs) out)))))
(define (contents ht) (sorted (hash-table->alist ht)))

(define (error-raised? thunk)
  (guard (e (#t #t)) (thunk) #f))

;; The default equality predicate is equal?.
(let ((ht (make-hash-table)))
  (hash-table-set! ht (list 1 2) 'a)
  (hash-table-set! ht "x" 'b)
  (hash-table-set! ht 3 'c)
  (show 'default (hash-table-ref ht (list 1 2)) (hash-table-ref/default ht (string #\x) 'no)
        (hash-table-size ht) (contents ht)
        (procedure? (hash-table-equivalence-function ht))
        (procedure? (hash-table-hash-function ht))))

(let ((ht (make-hash-table eq?)))
  (hash-table-set! ht 'a 1)
  (hash-table-set! ht 'b 2)
  (hash-table-set! ht 'a 3)
  (show 'eq (hash-table-ref ht 'a) (hash-table-ref ht 'c (lambda () 'none)) (hash-table-exists? ht 'b)
        (hash-table-exists? ht 'c) (error-raised? (lambda () (hash-table-ref ht 'c))))
  (hash-table-update! ht 'a (lambda (v) (* v 10)))
  (hash-table-update! ht 'c (lambda (v) (+ v 1)) (lambda () 0))
  (hash-table-update!/default ht 'd (lambda (v) (cons 'd v)) '())
  (show 'update (contents ht))
  (hash-table-delete! ht 'b)
  (hash-table-delete! ht 'z)
  (show 'delete (contents ht) (sorted (hash-table-keys ht)) (sorted (hash-table-values ht)))
  (let ((seen '()))
    (hash-table-walk ht (lambda (k v) (set! seen (cons k seen))))
    (show 'walk (sorted seen)))
  (show 'fold (sorted (hash-table-fold ht (lambda (k v acc) (cons k acc)) '())))
  ;; A copy is a mutable table of its own.
  (let ((copy (hash-table-copy ht)))
    (hash-table-set! copy 'e 5)
    (show 'copy (contents copy) (contents ht)))
  (let ((other (alist->hash-table '((x . 24) (a . 0)) eq?)))
    (hash-table-merge! ht other)
    (show 'merge (contents ht))))

;; Strings, case-insensitively with string-ci-hash, and alist->hash-table's default, equal?.
(let ((ht (make-hash-table string-ci=? string-ci-hash)))
  (hash-table-set! ht "Cat" 'black)
  (hash-table-set! ht "DOG" 'white)
  (show 'string-ci (hash-table-ref ht "cat") (hash-table-ref ht "dog") (hash-table-size ht)))
(show 'alist (contents (alist->hash-table '(((1) . one) ((2) . two)))))
(show 'alist (hash-table-ref (alist->hash-table '(("k" . v))) (string #\k)))

;; The hash functions: equal values hash the same, and below a bound.
(show 'hashes (= (hash (list 1 "a")) (hash (list 1 (string #\a)))) (< (hash 'x 7) 7)
      (= (string-hash "abc") (string-hash (string #\a #\b #\c))) (< (string-hash "abc" 3) 3)
      (= (string-ci-hash "aBc") (string-ci-hash "AbC")) (< (string-ci-hash "abc" 5) 5)
      (let ((x (vector 1))) (= (hash-by-identity x) (hash-by-identity x))) (< (hash-by-identity 'x 11) 11)
      (hash-table? (make-hash-table)) (hash-table? '()))

;; Many keys.
(let ((ht (make-hash-table)))
  (do ((i 0 (+ i 1))) ((= i 1000)) (hash-table-set! ht i (* i i)))
  (show 'many (hash-table-size ht) (hash-table-ref/default ht 25 #f) (hash-table-ref/default ht 1000 #f)))
