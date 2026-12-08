;; SRFI 115's document's examples, part 6 of 6 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-6")

;; Character sets
(test-match #t (regexp-matches '(* #\-) "---"))
(test-match #f (regexp-matches '(* #\-) "-_-"))
(define char-set:vowels (string->char-set "aeiou"))
(test '("v" "o" "w" "e" "ls") (regexp-partition `(+ ,char-set:vowels) "vowels"))
(test-match #t (regexp-matches '(* ("aeiou")) "oui"))
(test-match #f (regexp-matches '(* ("aeiou")) "ouais"))
(test-match #t (regexp-matches '(* ("e\x0301;")) "e\x0301;"))
(test-match #f (regexp-matches '("e\x0301;") "e\x0301;"))
(test-match #t (regexp-matches '("e\x0301;") "e"))
(test-match #t (regexp-matches '("e\x0301;") "\x0301;"))
(test-match #f (regexp-matches '("e\x0301;") "\x00E9;"))
(test-match #t (regexp-matches '(* (/ "AZ09")) "R2D2"))
(test-match #f (regexp-matches '(* (/ "AZ09")) "C-3PO"))
(test-match #t (regexp-matches '(* (- (/ "az") ("aeiou"))) "xyzzy"))
(test-match #f (regexp-matches '(* (- (/ "az") ("aeiou"))) "vowels"))
(test-match #t (regexp-matches '(* (& (/ "az") (~ ("aeiou")))) "xyzzy"))
(test-match #f (regexp-matches '(* (& (/ "az") (~ ("aeiou")))) "vowels"))

;; Boundary assertions
(test-match #t (regexp-search '(: bow "foo") "foo"))
(test-match #t (regexp-search '(: bow "foo") "<foo>>"))
(test-match #f (regexp-search '(: bow "foo") "snafoo"))
(test-match #t (regexp-search '(: "foo" eow) "foo"))
(test-match #t (regexp-search '(: "foo" eow) "foo!"))
(test-match #f (regexp-search '(: "foo" eow) "foobar"))

;; Look-around patterns
(test-match #t (regexp-matches '(: "regular" (look-ahead " expression") " expression") "regular expression"))
(test-match #f (regexp-matches '(: "regular" (look-ahead " ") "expression") "regular expression"))

(test-end "srfi-115-examples-6")
