;; SRFI 115's document's examples, part 4 of 6 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-4")

(test-match #t (regexp-search '(w/nocase "SMALL" (w/case "BIG")) "smallBIGsmall"))
(test-match #f (regexp-search '(w/nocase (~ (w/case ("Aab")))) "b"))
(test-match #t (regexp-search '(w/ascii bos (* alpha) eos) "English"))
(test-match #f (regexp-search '(w/ascii bos (* alpha) eos) "Ελληνική"))
(test-match #t (regexp-search '(w/unicode bos (* alpha) eos) "English"))
(test-match #t (regexp-search '(w/unicode bos (* alpha) eos) "Ελληνική"))
(let ((number '($ (+ digit))))
  (test '("555" "867" "5309")
        (cdr (regexp-match->list (regexp-search `(: ,number "-" ,number "-" ,number) "555-867-5309"))))
  (test '("555" "5309")
        (cdr (regexp-match->list
              (regexp-search `(: ,number "-" (w/nocapture ,number) "-" ,number) "555-867-5309")))))

(test-end "srfi-115-examples-4")
