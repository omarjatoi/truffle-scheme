;; SRFI 115's names, part 9 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-9")

;; Long strings and patterns (tests/space/srfi-115-1m.scm has a million characters)
(let ((s (string-append (make-string 20000 #\a) "b")))
  (test 0 (regexp-match-submatch-start (regexp-search '(: (+ "a") "b") s) 0))
  (test #t (matches? '(* (or "a" "aa" "b")) s))
  (test 20001 (string-length (regexp-match-submatch (regexp-search '(: (* (* "a")) "b") s) 0))))
(test #t (matches? (make-string 5000 #\x) (make-string 5000 #\x)))

;; Errors: an invalid SRE, a field that names no submatch
(test-error (regexp '(frobnicate)))
(test-error (regexp '(: "a" . "b")))
(test-error (regexp '(char-set "ab" "cd")))
(test-error (regexp '(w/nocase "a" "b" (/ "a"))))
(test-error (regexp '(backref 1)))
(test-error (regexp-match-submatch (regexp-matches '(-> x "a") "a") 'y))

(test-end "srfi-115-api-9")
