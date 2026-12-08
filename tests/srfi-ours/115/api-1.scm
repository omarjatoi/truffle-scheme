;; SRFI 115: every exported name, beyond the vendored test and the document's examples: Unicode and
;; ASCII contexts (the named sets are SRFI 14's, so they agree with (scheme char)'s predicates),
;; case-insensitive matching by simple case folding, the patterns chibi's reading departs from
;; the SRFI on (srfi.115.sld, 115/regexp.scm's header), optional arguments, and errors.
;; In 9 parts, api-1.scm to api-9.scm, so that each, compiled at once, runs well
;; within the runner's time for a file.
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-1")

;; regexp, regexp?, rx, regexp->sre, valid-sre?, char-set->sre
(let ((re (regexp '(: "a" (+ "b")))))
  (test #t (regexp? re))
  (test #f (regexp? '(: "a" (+ "b"))))
  (test #t (eq? re (regexp re)))
  (test '(: "a" (+ "b")) (regexp->sre re))
  (test #t (matches? re "abbb")))
(test #t (regexp? (rx "a" (* "b"))))
(test #t (matches? (rx "a" (* "b")) "abb"))
(test #t (let ((n 2)) (matches? (rx (= ,n "x")) "xx")))
(test #t (valid-sre? '(: bos (+ alpha) eos)))
(test #f (valid-sre? '(frobnicate "x")))
(test #f (valid-sre? '(char-set "ab" "cd")))
(test #f (valid-sre? 42))
(test '("xyz") (char-set->sre (string->char-set "zyx")))
(test #t (matches? `(* ,(char-set->sre (string->char-set "xyz"))) "zyxxy"))
(test #t (matches? `(* ,(char-set->sre (char-set-union char-set:letter (char-set #\-)))) "Ελ-x"))

;; regexp-matches and regexp-search with start and end
(test '("bc") (regexp-match->list (regexp-matches "bc" "abcd" 1 3)))
(test #f (regexp-matches "bc" "abcd" 1))
(test #t (regexp-matches? '(* "a") "aaa"))
(test #f (regexp-matches? "a" "ab"))
(test '("c") (search->list "c" "abcabc" 3))
(test #f (search->list "c" "abcabc" 3 5))
(test '("") (search->list '(* "z") "abc"))
(test #f (regexp-match? "a"))

;; regexp-fold with finish, start and end
(test '(7 "y" "x")
      (regexp-fold '(+ alpha)
                   (lambda (i m str acc) (cons (regexp-match-submatch m 0) acc))
                   '()
                   "1 x 2 y 3"
                   (lambda (i m str acc) (cons i acc))
                   1 7))
(test '("b" "c") (regexp-extract '(+ alpha) "a b c d" 1 6))
(test '("b" "c") (regexp-split " " "a b c d" 2 5))
(test '(" " "b" " ") (regexp-partition '(+ alpha) "a b c" 1 4))

(test-end "srfi-115-api-1")
