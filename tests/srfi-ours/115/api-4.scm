;; SRFI 115's names, part 4 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-4")

(test '("b") (search->list '(: (look-behind "a") "b") "cbab"))
(test '("b") (search->list '(: (neg-look-behind "c") "b") "cbab"))
(test '("a") (search->list '(: "a" (neg-look-ahead "b")) "abac"))
(test '("foo") (search->list '(word "foo") "a foo b"))
(test #f (search->list '(word "foo") "afoob"))
(test '("bar") (search->list '(word+ (/ "az")) "123 bar"))
(test '("x_1") (search->list 'word "-x_1-"))
(test '("a" "b") (regexp-extract '(: bol alpha) "a\nb"))
(test '("a" "b") (regexp-extract '(: alpha eol) "a\nb"))
(test '("bc") (search->list '(: nwb "bc") "abc"))
(test '("b") (search->list '(: bos "b") "b"))
(test #f (search->list '(: bos "b") "ab"))
(test '("a") (search->list '(: "a" eos) "ba"))
(test '("") (search->list 'epsilon "ab"))

(test-end "srfi-115-api-4")
