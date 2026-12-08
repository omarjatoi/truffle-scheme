;; SRFI 128, what tests/diff/srfi-128-comparators.scm can't compare with chibi-scheme (that file's
;; header gives the SRFI's text): hashes of = numbers of different exactness, and the default
;; comparator's order of pairs, of vectors of different lengths and of bytevectors.
(import (scheme base) (chibi test) (srfi 128))

(test-begin "srfi-128-departures")

(define dc (make-default-comparator))

;; A hash function gives values its comparator calls the same one hash.
(test #t (= (number-hash 2) (number-hash 2.0)))
(test #t (= (comparator-hash real-comparator 1/2) (comparator-hash real-comparator 0.5)))
(test #t (= (default-hash '(1 #(2))) (default-hash '(1.0 #(2.0)))))
(test #t (=? dc '(1 #(2)) '(1.0 #(2.0))))

;; Pairs compare as make-pair-comparator's of default comparators.
(test #t (<? dc '(1 2) '(1 3)))
(test #f (<? dc '(1 3) '(1 2)))

;; Vectors compare as make-vector-comparator's: by length first.
(test #t (<? dc #(9) #(0 0)))
(test #f (<? dc #(0 0) #(9)))

;; Bytevectors compare as vectors of exact integers.
(test #t (<? dc (bytevector 1 2) (bytevector 1 3)))
(test #t (<? dc (bytevector 9) (bytevector 0 0)))
(test #f (<? dc (bytevector 1 3) (bytevector 1 2)))

(test-end "srfi-128-departures")
