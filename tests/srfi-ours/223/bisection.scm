;; SRFI 223, through the library: the SRFI's own test (tests/srfi/223/test.scm) includes the
;; sample's file, so this calls every name (srfi 223) exports, from the SRFI document's
;; specification, and a search of a sequence far longer than memory holds, whose recursion is
;; in tail position.
(import (scheme base) (scheme char) (chibi test) (srfi 223))

(test-begin "srfi-223")

;; vector-bisect-left: the leftmost index whose element is not less than val.
(test 1 (vector-bisect-left #(1 2 2 3 5) 2 <))
(test 0 (vector-bisect-left #(1 2 2 3 5) 0 <))
(test 5 (vector-bisect-left #(1 2 2 3 5) 9 <))
(test 0 (vector-bisect-left #() 1 <))
(test 2 (vector-bisect-left #(1 2 2 3 5) 2 < 2 5))

;; vector-bisect-right: the leftmost index after val and everything less than it.
(test 3 (vector-bisect-right #(1 2 2 3 5) 2 <))
(test 0 (vector-bisect-right #(1 2 2 3 5) 0 <))
(test 5 (vector-bisect-right #(1 2 2 3 5) 9 <))
(test 1 (vector-bisect-right #(1 2 2 3 5) 2 < 0 1))
(test 2 (vector-bisect-right #("apple" "Banana" "cherry") "BANANA" string-ci<?))

;; bisect-left and bisect-right on a sequence with no storage: lo when val is less than
;; everything, hi when it is greater.
(define (square-ref _ i) (* i i))
(test 4 (bisect-left #f 16 square-ref < 0 100))
(test 5 (bisect-right #f 16 square-ref < 0 100))
(test 5 (bisect-left #f 17 square-ref < 0 100))
(test 3 (bisect-left #f -1 square-ref < 3 100))
(test 100 (bisect-right #f 1000000 square-ref < 0 100))

;; A sequence with negative indexes.
(define (shifted-ref v i) (vector-ref v (+ i 3)))
(test -2 (bisect-left #(1 2 3 4 5) 2 shifted-ref < -3 2))
(test 0 (bisect-right #(1 2 3 4 5) 3 shifted-ref < -3 2))

;; bisection with lo-hi-proc: both arities.
(define-values (list-bisect-left list-bisect-right)
  (bisection list-ref (lambda (l) (values 0 (length l)))))
(test 2 (list-bisect-left '(1 3 5 7) 5 <))
(test 3 (list-bisect-right '(1 3 5 7) 5 <))
(test 1 (list-bisect-left '(1 3 5 7) 0 < 1 3))
(test 3 (list-bisect-right '(1 3 5 7) 9 < 1 3))

;; bisection without lo-hi-proc: lo and hi are mandatory.
(define-values (string-bisect-left string-bisect-right) (bisection string-ref))
(test 2 (string-bisect-left "acegi" #\e char<? 0 5))
(test 3 (string-bisect-right "acegi" #\e char<? 0 5))
(test-error (string-bisect-left "acegi" #\e char<?))
(test-error (string-bisect-right "acegi" #\e char<?))

;; A search over 2^60 positions: sixty steps, in constant space.
(test (expt 2 30) (bisect-left #f (expt 2 60) square-ref < 0 (expt 2 60)))

(test-end)
(test-exit)
