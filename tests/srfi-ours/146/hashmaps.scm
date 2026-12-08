;; SRFI 146's tests of ours (tests/srfi-ours/README.md), of (srfi 146 hash), beside the
;; repository's: large hashmaps (the HAMT's levels), hashes that collide (its collision nodes, and
;; the bit operations of 146/bits.scm that index it), proper inclusion, and continuations captured
;; in the procedures a hashmap calls, resumed after the call returned: hashmaps are persistent, so
;; each resumption sees the one it was captured in.
(import (scheme base)
        (chibi test)
        (srfi 128)
        (srfi 146 hash))

(define number-comparator (make-comparator real? = < number-hash))

(define (iota-list n)
  (let loop ((i (- n 1)) (acc '()))
    (if (< i 0) acc (loop (- i 1) (cons i acc)))))

;; A merge sort for the hashmaps' keys, whose order is the hashes'.
(define (list-sort-numbers list)
  (define (merge a b)
    (cond ((null? a) b)
          ((null? b) a)
          ((< (car b) (car a)) (cons (car b) (merge a (cdr b))))
          (else (cons (car a) (merge (cdr a) b)))))
  (let sort ((list list) (n (length list)))
    (if (< n 2)
        (if (= n 0) '() (cons (car list) '()))
        (let ((half (quotient n 2)))
          (merge (sort list half) (sort (list-tail list half) (- n half)))))))

(test-group "large hashmaps"
  (define n 20000)
  (define h
    (let loop ((i 0) (h (hashmap number-comparator)))
      (if (= i n) h (loop (+ i 1) (hashmap-set h i (* i i))))))
  (test n (hashmap-size h))
  (test (* 12345 12345) (hashmap-ref h 12345))
  (test #f (hashmap-contains? h n))
  (test (/ (* n (- n 1)) 2) (hashmap-fold (lambda (k v acc) (+ k acc)) 0 h))
  (let ((odds (hashmap-remove (lambda (k v) (even? k)) h)))
    (test (/ n 2) (hashmap-size odds))
    (test #t (hashmap-every? (lambda (k v) (odd? k)) odds))
    (test 0 (hashmap-size (hashmap-delete-all odds (hashmap-keys odds)))))
  (test n (hashmap-size (hashmap-union h (hashmap number-comparator 0 'zero))))
  (test 0 (hashmap-ref (hashmap-union h (hashmap number-comparator 0 'zero)) 0)))

(test-group "hashmaps whose keys' hashes collide"
  ;; Every key's hash is the same: one collision node at the root.
  (define same (make-comparator exact-integer? = #f (lambda (n) 42)))
  ;; Hashes that agree in their low bits and differ above them, a HAMT level or two down,
  ;; and keys that share a hash in threes.
  (define deep (make-comparator exact-integer? = #f (lambda (n) (* (quotient n 3) 1048576))))
  (define (fill comparator n)
    (let loop ((i 0) (h (hashmap comparator)))
      (if (= i n) h (loop (+ i 1) (hashmap-set h i (- i))))))
  (let ((h (fill same 50)))
    (test 50 (hashmap-size h))
    (test -37 (hashmap-ref h 37))
    (test 49 (hashmap-size (hashmap-delete h 37)))
    (test #f (hashmap-contains? (hashmap-delete h 37) 37))
    (test -36 (hashmap-ref (hashmap-delete h 37) 36)))
  (let ((h (fill deep 3000)))
    (test 3000 (hashmap-size h))
    (test -2999 (hashmap-ref h 2999))
    (test 'none (hashmap-ref/default (hashmap-delete h 1500) 1500 'none))
    (test -1501 (hashmap-ref (hashmap-delete h 1500) 1501))
    (test (iota-list 3000)
          (list-sort-numbers (hashmap-keys h)))
    (test 0 (hashmap-size
             (let loop ((i 0) (h h))
               (if (= i 3000) h (loop (+ i 1) (hashmap-delete h i))))))))


(test-group "proper inclusion"
  (define c (make-default-comparator))
  (define a (hashmap number-comparator 1 'a))
  (define b (hashmap number-comparator 2 'b))
  (define ab (hashmap number-comparator 1 'a 2 'b))
  (test #f (hashmap<? c a b))
  (test #f (hashmap>? c a b))
  (test #t (hashmap<? c a ab))
  (test #f (hashmap<? c ab ab))
  (test #t (hashmap>? c ab b))
  (test #f (hashmap>? c b ab))
  (test #f (hashmap<=? c a b))
  (test #f (hashmap>=? c a b))
  (test #t (hashmap>=? c ab a a)))

(test-group "continuations captured in a fold, resumed after it returned"
  (define h (hashmap number-comparator 1 'a 2 'b 3 'c 4 'd))
  (define (resumed fold structure)
    ;; Capture at the first key the fold visits, let the fold finish, then resume there twice
    ;; with another accumulator: each run folds the rest of the same structure.
    (let ((k #f) (runs '()))
      (let ((result (fold (lambda (key value acc)
                            (if (null? acc)
                                (call/cc (lambda (c) (set! k c) (cons key acc)))
                                (cons key acc)))
                          '()
                          structure)))
        (set! runs (cons (length result) runs))
        (if (< (length runs) 3)
            (k (list 'x 'y 'z))
            (reverse runs)))))
  (test '(4 6 6) (resumed hashmap-fold h))
  (test 4 (hashmap-size h)))

(test-group "continuations captured in an update, resumed twice"
  (define h (hashmap number-comparator 1 10 2 20 3 30))
  (define (resumed update ref structure)
    (let ((k #f) (results '()))
      (let ((new (update structure 2
                         (lambda (value)
                           (call/cc (lambda (c) (set! k c) (+ value 1)))))))
        (set! results (cons (ref new 2) results))
        (if (< (length results) 3)
            (k (* 100 (length results)))
            (list (reverse results) (ref structure 2))))))
  (test '((21 100 200) 20) (resumed hashmap-update hashmap-ref h)))
