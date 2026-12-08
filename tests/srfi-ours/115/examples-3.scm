;; SRFI 115's document's examples, part 3 of 6 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-3")

;; Basic patterns
(test-match #t (regexp-search "needle" "hayneedlehay"))
(test-match #f (regexp-search "needle" "haynEEdlehay"))
(test-match #t (regexp-search '(: "one" space "two" space "three") "one two three"))
(test-match #t (regexp-search '(or "eeney" "meeney" "miney") "meeney"))
(test-match #f (regexp-search '(or "eeney" "meeney" "miney") "moe"))
(test-match #f (regexp-search "needle" "haynEEdlehay"))
(test-match #t (regexp-search '(w/nocase "needle") "haynEEdlehay"))
(test-match #t (regexp-search '(~ ("Aab")) "B"))
(test-match #f (regexp-search '(~ ("Aab")) "b"))
(test-match #f (regexp-search '(w/nocase (~ ("Aab"))) "B"))
(test-match #f (regexp-search '(w/nocase (~ ("Aab"))) "b"))
(test-match #f (regexp-search '(~ (w/nocase ("Aab"))) "B"))
(test-match #f (regexp-search '(~ (w/nocase ("Aab"))) "b"))

(test-end "srfi-115-examples-3")
