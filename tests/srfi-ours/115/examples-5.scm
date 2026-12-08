;; SRFI 115's document's examples, part 5 of 6 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-5")

;; Repeating patterns
(test-match #t (regexp-search '(: "match" (? "es") "!") "matches!"))
(test-match #t (regexp-search '(: "match" (? "es") "!") "match!"))
(test-match #f (regexp-search '(: "match" (? "es") "!") "matche!"))
(test-match #t (regexp-search '(: "<" (* (~ #\>)) ">") "<html>"))
(test-match #t (regexp-search '(: "<" (* (~ #\>)) ">") "<>"))
(test-match #f (regexp-search '(: "<" (* (~ #\>)) ">") "<html"))
(test-match #t (regexp-search '(: "<" (+ (~ #\>)) ">") "<html>"))
(test-match #t (regexp-search '(: "<" (+ (~ #\>)) ">") "<a>"))
(test-match #f (regexp-search '(: "<" (+ (~ #\>)) ">") "<>"))
(test-match #t (regexp-search '(: "<" (>= 3 (~ #\>)) ">") "<table>"))
(test-match #t (regexp-search '(: "<" (>= 3 (~ #\>)) ">") "<pre>"))
(test-match #f (regexp-search '(: "<" (>= 3 (~ #\>)) ">") "<tr>"))
(test-match #t (regexp-search '(: "<" (= 4 (~ #\>)) ">") "<html>"))
(test-match #f (regexp-search '(: "<" (= 4 (~ #\>)) ">") "<table>"))
(test-match #t (regexp-search '(: (= 3 (** 1 3 numeric) ".") (** 1 3 numeric)) "192.168.1.10"))
(test-match #f (regexp-search '(: (= 3 (** 1 3 numeric) ".") (** 1 3 numeric)) "192.168.1"))
(test-match #f (regexp-search '(: (= 3 (** 1 3 numeric) ".") (** 1 3 numeric)) "192.0168.1.10"))

(test-end "srfi-115-examples-5")
