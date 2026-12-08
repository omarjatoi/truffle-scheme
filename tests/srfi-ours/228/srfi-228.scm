;; SRFI 228's tests: the repository's (tests/srfi/228/srfi-228-test.scm), which are written for
;; chibi-scheme's top level and import, in a cond-expand that only chibi takes, (chibi test), SRFI
;; 1, 128 and 132's list-sort; then tests of ours, of what they leave out.
(import (scheme base)
        (scheme char)
        (chibi test)
        (srfi 128)
        (srfi 228))

;; SRFI 132's list-sort, which the tests use (stable, as SRFI 132's is): a merge sort.
(define (list-sort less? list)
  (define (merge a b)
    (cond ((null? a) b)
          ((null? b) a)
          ((less? (car b) (car a)) (cons (car b) (merge a (cdr b))))
          (else (cons (car a) (merge (cdr a) b)))))
  (let sort ((list list) (n (length list)))
    (if (< n 2)
        (if (= n 0) '() (cons (car list) '()))
        (let ((half (quotient n 2)))
          (merge (sort list half) (sort (list-tail list half) (- n half)))))))

(include "../../srfi/228/srfi-228-test.scm")

(test-group "ours"
  (define-record-type point (make-point x y) point? (x point-x) (y point-y))
  (define point-comparator
    (make-product-comparator
     (make-wrapper-comparator point? point-x real-comparator)
     (make-wrapper-comparator point? point-y real-comparator)))
  (define number-or-string (make-sum-comparator real-comparator string-comparator))

  (test-assert (comparator? point-comparator))
  (test-assert (comparator-ordered? point-comparator))
  (test-assert (comparator-hashable? point-comparator))
  (test-assert (=? point-comparator (make-point 1 2) (make-point 1 2.0)))
  (test-assert (<? point-comparator (make-point 1 2) (make-point 1 3) (make-point 2 0)))
  (test (number-hash 1)
        (comparator-hash (make-wrapper-comparator point? point-x real-comparator) (make-point 1 3)))
  (test (comparator-hash point-comparator (make-point 1 2))
        (comparator-hash point-comparator (make-point 1.0 2)))
  (test-assert (exact-integer? (comparator-hash point-comparator (make-point 1 2))))
  (test-not (comparator-test-type point-comparator 1))

  (test-assert (comparator-test-type number-or-string 1))
  (test-assert (comparator-test-type number-or-string "a"))
  (test-not (comparator-test-type number-or-string #\a))
  (test-assert (<? number-or-string 1/2 2 "a" "b"))
  (test-not (<? number-or-string "a" 1))
  (test-not (=? number-or-string 1 "1"))
  (test-assert (=? number-or-string "a" "a"))
  (test (string-hash "a") (comparator-hash number-or-string "a"))
  (test (number-hash 1) (comparator-hash number-or-string 1))
  (test-not (comparator-ordered? (make-sum-comparator real-comparator (make-eq-comparator))))
  (test-not (comparator-hashable? (make-product-comparator real-comparator
                                                           (make-comparator real? = < #f))))

  (test-assert (eq? comparator-one (make-product-comparator)))
  (test-assert (eq? comparator-zero (make-sum-comparator)))
  (test-assert (comparator-test-type comparator-one 'anything))
  (test-assert (=? comparator-one 1 "one"))
  (test-not (<? comparator-one 1 2))
  (test 0 (comparator-hash comparator-one 'anything))
  (test-not (comparator-test-type comparator-zero 'anything))
  (test-error (=? comparator-zero 1 1))
  (test-error (<? comparator-zero 1 2))
  (test-error (comparator-hash comparator-zero 1)))
