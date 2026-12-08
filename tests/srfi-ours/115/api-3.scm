;; SRFI 115's names, part 3 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-3")

;; Every spelling of the patterns
(test #t (matches? '(seq (zero-or-more "a") (one-or-more "b") (optional "c")) "aabb"))
(test #t (matches? '(: (exactly 2 "a") (at-least 1 "b") (repeated 0 1 "c")) "aabbbc"))
(test #t (matches? '(|\|| "x" "y") "y"))
(test #f (matches? '(or) "x"))
(test '("ab" "a" "b") (regexp-match->list (regexp-matches '(: (submatch "a") (submatch-named n "b")) "ab")))
;; A non-greedy pattern takes the shortest submatch within the leftmost-longest match.
(test '("<a><b>" "a") (search->list '(: "<" ($ (*? any)) ">" (* any)) "<a><b>"))
(test '("<a><b>" "a><b") (search->list '(: "<" ($ (* any)) ">" (* any)) "<a><b>"))
(test '("<a><b>" "a") (search->list '(: "<" ($ (non-greedy-zero-or-more any)) ">" (* any)) "<a><b>"))
(test '("xa" "") (search->list '(: "x" ($ (?? "a")) "a") "xa"))
(test '("xa" "") (search->list '(: "x" ($ (non-greedy-optional "a")) "a") "xa"))
(test '("xaaa" "a") (search->list '(: "x" ($ (**? 1 3 "a")) (* "a")) "xaaa"))
(test '("xaaa" "a") (search->list '(: "x" ($ (non-greedy-repeated 1 3 "a")) (* "a")) "xaaa"))

(test-end "srfi-115-api-3")
