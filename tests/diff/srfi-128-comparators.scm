(import (scheme base) (scheme char) (scheme write) (srfi 128))

;; M15-21: SRFI 128, Comparators (reduced), with SRFI 162's additions, which chibi-scheme's
;; (srfi 128) has too. No hash value is written, as each implementation hashes its own way: only
;; whether hashes are equal where the comparators call values the same, and their type.
;;
;; Not compared: where chibi-scheme 0.12 departs from SRFI 128 (design.md D19), which
;; tests/srfi-ours/128/departures.scm checks of ours.
;; - Its number-hash, default-hash and so real-comparator's and default-comparator's hashes, of
;;   = numbers of different exactness: (number-hash 2) and (number-hash 2.0) differ, and so do
;;   (default-hash '(1)) and (default-hash '(1.0)). SRFI 128: a hash function "returns the same
;;   value on two objects if the equality predicate says they are the same", and the default
;;   comparator, whose hash function default-hash is, compares numbers with "= and <".
;; - Its default comparator's order of pairs, of vectors of different lengths, and of
;;   bytevectors: (<? (make-default-comparator) '(1 2) '(1 3)), (<? (make-default-comparator) #(1)
;;   #(0 0)) and (<? (make-default-comparator) (bytevector 1 2) (bytevector 1 3)) are #f. SRFI 128:
;;   pairs compare as "a comparator returned by make-pair-comparator with default comparators as
;;   arguments", which compares the cdrs when the cars are equal; vectors as
;;   make-vector-comparator's, whose ordering predicate returns #t if "the results of applying
;;   length to the first vector is less than the result of applying length to the second"; and
;;   bytevectors as (make-vector-comparator (make-comparator exact-integer? = < number-hash)
;;   bytevector? bytevector-length bytevector-u8-ref).
(define (show . xs) (write xs) (newline))

(define (error-raised? thunk)
  (guard (e (#t #t)) (thunk) #f))

(define boolean<? (lambda (a b) (and (not a) b)))
(define my-real (make-comparator real? = < number-hash))
(define my-string (make-comparator string? string=? string<? string-hash))
(define my-boolean (make-comparator boolean? boolean=? boolean<? boolean-hash))
(define degenerate (make-comparator (lambda (x) #t) equal? #f #f))
(define pairs (make-pair-comparator my-real my-string))
(define lists (make-list-comparator my-real list? null? car cdr))
(define vectors (make-vector-comparator my-real vector? vector-length vector-ref))
(define dc (make-default-comparator))

;; Predicates, accessors and invokers.
(show (comparator? my-real) (comparator? car) (comparator? dc))
(show (comparator-ordered? my-real) (comparator-hashable? my-real)
      (comparator-ordered? degenerate) (comparator-hashable? degenerate))
(show (comparator-test-type my-real 1.5) (comparator-test-type my-real "a")
      (comparator-check-type my-string "a") (error-raised? (lambda () (comparator-check-type my-string 1))))
(show ((comparator-type-test-predicate my-real) 2) ((comparator-equality-predicate my-real) 1 1.0)
      ((comparator-ordering-predicate my-real) 1 2) (exact-integer? ((comparator-hash-function my-real) 5)))
(show (= (comparator-hash my-real 2) (comparator-hash my-real (+ 1 1))))

;; Comparison predicates, with several objects.
(show (=? my-real 1 1.0 1) (=? my-real 1 2) (<? my-real 1 2 3) (<? my-real 1 3 2)
      (>? my-real 3 2 1) (<=? my-real 1 1 2) (>=? my-real 2 2 1) (>=? my-real 1 2))
(show (<? my-boolean #f #t) (<? my-boolean #t #f) (=? my-boolean #t #t))
(show (<? my-string "abc" "abd") (>? my-string "b" "a") (=? my-string "x" (string #\x)))

;; Pair, list and vector comparators.
(show (comparator-test-type pairs '(1 . "a")) (comparator-test-type pairs '("a" . 1))
      (=? pairs '(1 . "a") '(1.0 . "a")) (<? pairs '(1 . "b") '(2 . "a")) (<? pairs '(1 . "a") '(1 . "b")))
(show (= (comparator-hash pairs '(1 . "a")) (comparator-hash pairs (cons 1 (string #\a)))))
(show (comparator-test-type lists '(1 2 3)) (comparator-test-type lists '(1 a))
      (=? lists '(1 2) '(1.0 2)) (<? lists '() '(1)) (<? lists '(1 2) '(1 3)) (<? lists '(1 2) '(1 2 0))
      (<? lists '(2) '(1 5)))
(show (= (comparator-hash lists '(1.5 2)) (comparator-hash lists (list 1.5 2))))
(show (comparator-test-type vectors #(1 2)) (=? vectors #(1 2) #(1 2.0)) (<? vectors #(9) #(1 1))
      (<? vectors #(1 2) #(1 3)) (>? vectors #(1 3) #(1 2)))

;; eq?, eqv? and equal? comparators.
(define s (string #\a))
(show (=? (make-eq-comparator) s s) (=? (make-eq-comparator) 'a 'a)
      (=? (make-eqv-comparator) 1.5 1.5) (=? (make-equal-comparator) (list 1 "a") (list 1 "a"))
      (=? (make-equal-comparator) (list 1) (list 2)))
(show (= (comparator-hash (make-equal-comparator) (list 1 (vector "a" #\b)))
         (comparator-hash (make-equal-comparator) (list 1 (vector (string #\a) #\b)))))

;; The default comparator, within each type and across those SRFI 128 orders.
(show (=? dc 1 1.0) (<? dc 1 2) (<? dc 1/2 0.75) (=? dc "a" "a") (<? dc "a" "b") (<? dc #\a #\b)
      (<? dc #f #t) (=? dc 'a 'a) (<? dc #(1 2) #(1 3))
      (=? dc (bytevector 1 2) (bytevector 1 2)))
(show (<? dc '() '(1)) (<? dc '(1) '()) (=? dc '() '()))
(show (= (default-hash '(1 "a" #\b #(2 3.5))) (default-hash (list 1 (string #\a) #\b (vector 2 3.5)))))
(show (= (default-hash 1) (number-hash 1)) (= (default-hash "ab") (string-hash "ab"))
      (= (default-hash #\a) (char-hash #\a)) (= (default-hash 'ab) (symbol-hash 'ab))
      (= (default-hash #t) (boolean-hash #t)))
(show (= (string-ci-hash "ABC") (string-ci-hash "abc")) (= (char-ci-hash #\A) (char-ci-hash #\a)))
(show (map (lambda (h) (and (exact-integer? h) (not (negative? h))))
           (list (default-hash '(1 2)) (boolean-hash #f) (char-hash #\z) (string-hash "")
                 (symbol-hash 'x) (number-hash 1/3) (number-hash 2.5))))
(show (exact-integer? (hash-bound)) (exact-integer? (hash-salt)) (< (hash-salt) (hash-bound)))

;; comparator-if<=>
(show (comparator-if<=> my-real 1 2 'less 'equal 'greater)
      (comparator-if<=> my-real 2 2 'less 'equal 'greater)
      (comparator-if<=> my-real 3 2 'less 'equal 'greater)
      (comparator-if<=> "a" "b" 'less 'equal 'greater))

;; SRFI 162's procedures and comparators.
(show (comparator-max real-comparator 1 5 3) (comparator-min real-comparator 4 2 8)
      (comparator-max-in-list string-comparator '("b" "c" "a")) (comparator-min-in-list string-comparator '("b" "c" "a")))
(show (<? boolean-comparator #f #t) (<? real-comparator 1 2) (<? char-comparator #\a #\b)
      (=? char-ci-comparator #\a #\A) (<? string-comparator "a" "b") (=? string-ci-comparator "ab" "AB")
      (<? list-comparator '(1) '(2)) (<? vector-comparator #(1) #(2)) (=? default-comparator 1 1.0)
      (=? eq-comparator 'a 'a) (=? eqv-comparator 2 2) (=? equal-comparator "a" "a"))
(show (= (comparator-hash char-ci-comparator #\a) (comparator-hash char-ci-comparator #\A))
      (= (comparator-hash string-ci-comparator "Ab") (comparator-hash string-ci-comparator "aB")))
