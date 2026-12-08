;; SRFI 115's names, part 8 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-8")

;; nonl, control
(test #f (matches? 'nonl "\n"))
(test #f (matches? 'nonl "\r"))
(test #t (matches? 'nonl "a"))
(test #t (matches? 'control "\x0;"))
(test #t (matches? 'control "\x7F;"))
(test #t (matches? 'control "\x200B;"))
(test #t (matches? 'control "\xE000;"))
(test #t (matches? 'control "\x0378;"))
(test #f (matches? 'control "a"))
(test #f (matches? 'control " "))

;; Graphemes: extended clusters, Hangul syllables, regional indicators in pairs
(test '("a\x0300;" "b" "\r\n" "c") (regexp-extract 'grapheme "a\x0300;b\r\nc"))
(test '("\x1100;\x1161;\x11A8;" "\xAC00;\x11A8;" "\xAC01;") (regexp-extract 'grapheme "\x1100;\x1161;\x11A8;\xAC00;\x11A8;\xAC01;"))
(test '("\x1F1EF;\x1F1F5;" "\x1F1FA;\x1F1F8;" "\x1F1EB;")
      (regexp-extract 'grapheme "\x1F1EF;\x1F1F5;\x1F1FA;\x1F1F8;\x1F1EB;"))
(test '("e\x0301;" "x") (regexp-extract '(: bog grapheme eog) "e\x0301;x"))
(test #f (search->list '(: "e" eog) "e\x0301;"))
(test '("e") (search->list '(: "e" eog) "e\x0301;" 0 1))
(test 1 (regexp-match-submatch-start (regexp-search 'bog "e\x0301;x" 1) 0))
(test 2 (regexp-match-submatch-start (regexp-search '(: alpha eog) "e\x0301;x") 0))
(test '("\r\n") (search->list '(: bog "\r\n" eog) "a\r\nb"))
(test #f (search->list '(: "\r" eog) "\r\n"))
(test '("\x1F1F5;\x1F1FA;") (search->list '(: bog (+ any) eog) "\x1F1EF;\x1F1F5;\x1F1FA;\x1F1F8;" 1 3))
(test 1 (regexp-match-submatch-start (regexp-search '(: any bog) "\x1F1EF;\x1F1F5;\x1F1FA;") 0))

(test-end "srfi-115-api-8")
