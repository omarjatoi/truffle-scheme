;; SRFI 115's names, part 5 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-5")

(test #t (matches? '(char-set "abc") "b"))
(test #t (matches? '(char-range "az") "q"))
(test #t (matches? '(char-range #\a #\c "xz") "y"))
(test #t (matches? '(and alpha (~ ("x"))) "y"))
(test #f (matches? '(and alpha (~ ("x"))) "x"))
(test #t (matches? '(complement numeric) "a"))
(test #t (matches? '(difference alpha ("x")) "a"))
(test #t (matches? '(& ) "\x10FFFF;"))
(test #f (matches? '(w/ascii (&)) "é"))
(test #t (matches? '(* (w/case "a")) "aa"))

(test-end "srfi-115-api-5")
