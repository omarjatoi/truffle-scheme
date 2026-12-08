;; SRFI 115's document's examples, part 2 of 6 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-2")

(test "one_two three" (regexp-replace '(+ space) "one two three" "_"))
(test "one_two three" (regexp-replace '(+ space) "one two three" "_" 0 #f 0))
(test "one two_three" (regexp-replace '(+ space) "one two three" "_" 0 #f 1))
(test "one two three" (regexp-replace '(+ space) "one two three" "_" 0 #f 2))
(test "one_two_three" (regexp-replace-all '(+ space) "one two three" "_"))
(test #t (regexp-match? (regexp-matches "x" "x")))
(test #f (regexp-match? (regexp-matches "x" "y")))
(test 0 (regexp-match-count (regexp-matches "x" "x")))
(test 1 (regexp-match-count (regexp-matches '($ "x") "x")))
(test "foo" (regexp-match-submatch (regexp-search 'word "**foo**") 0))
(test "*foo*" (regexp-match-submatch (regexp-search '(: "*" ($ word) "*") "**foo**") 0))
(test "foo" (regexp-match-submatch (regexp-search '(: "*" ($ word) "*") "**foo**") 1))
(test 2 (regexp-match-submatch-start (regexp-search 'word "**foo**") 0))
(test 1 (regexp-match-submatch-start (regexp-search '(: "*" ($ word) "*") "**foo**") 0))
(test 2 (regexp-match-submatch-start (regexp-search '(: "*" ($ word) "*") "**foo**") 1))
(test 5 (regexp-match-submatch-end (regexp-search 'word "**foo**") 0))
(test 6 (regexp-match-submatch-end (regexp-search '(: "*" ($ word) "*") "**foo**") 0))
(test 5 (regexp-match-submatch-end (regexp-search '(: "*" ($ word) "*") "**foo**") 1))
(test '("cats & dogs" "cats" "dogs")
      (regexp-match->list
       (regexp-search '(: ($ word) (+ (or space punct)) ($ word)) "cats & dogs")))

(test-end "srfi-115-examples-2")
