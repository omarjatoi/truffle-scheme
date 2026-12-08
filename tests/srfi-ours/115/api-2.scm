;; SRFI 115's names, part 2 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-2")

;; regexp-replace: a submatch by number or name, pre, post, a list, a procedure
(test "b-a" (regexp-replace '(: ($ alpha) "-" ($ alpha)) "a-b" '(2 "-" 1)))
(test "x=1" (regexp-replace '(: (-> k alpha) ":" (-> v numeric)) "x:1" '(k "=" v)))
(test "a[a][-b]b" (regexp-replace "-" "a-b" '("[" pre "]" "[" 0 post "]")))
(test "A-b" (regexp-replace 'alpha "a-b" (lambda (m) (string-upcase (regexp-match-submatch m 0)))))
(test "a_b c" (regexp-replace " " "a b c" "_" 0 #f))
(test "b_c" (regexp-replace " " "a b c" "_" 2))
(test "a_b_c" (regexp-replace-all " " "a b c" "_"))
(test "b_c" (regexp-replace-all " " "a b c" "_" 2))
(test "abc" (regexp-replace-all "z" "abc" "_"))

;; regexp-match-count and submatches by name; an unmatched submatch
(let ((m (regexp-search '(: (-> first (+ alpha)) (? ($ "!")) " " (-> last (+ alpha))) "Ada Lovelace")))
  (test 3 (regexp-match-count m))
  (test "Ada" (regexp-match-submatch m 'first))
  (test "Lovelace" (regexp-match-submatch m 'last))
  (test 4 (regexp-match-submatch-start m 'last))
  (test 12 (regexp-match-submatch-end m 'last))
  (test #f (regexp-match-submatch m 2))
  (test #f (regexp-match-submatch-start m 2))
  (test #f (regexp-match-submatch-end m 2))
  (test '("Ada Lovelace" "Ada" #f "Lovelace") (regexp-match->list m)))
(test "b" (regexp-match-submatch (regexp-matches '(or (-> x "a") (-> x "b")) "b") 'x))

(test-end "srfi-115-api-2")
