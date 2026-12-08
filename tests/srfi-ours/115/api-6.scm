;; SRFI 115's names, part 6 of 9 (part 1 says what they test).
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-api-6")

;; Unicode context: SRFI 14's sets, which (scheme char)'s predicates agree with
(test #t (matches? '(+ alpha) "Ελληνική"))
(test #t (matches? '(+ numeric) "١٢٣"))
(test #t (matches? '(+ upper) "ÀΣЖ"))
(test #t (matches? '(+ lower) "àσж"))
(test #t (matches? 'title "\x01C5;"))
(test #t (matches? '(+ space) "\x3000;\x2028;\t"))
(test #t (matches? '(+ punct) "¿«»"))
(test #t (matches? '(+ symbol) "€∑"))
(test #t (matches? '(+ alnum) "x9٣"))
(test #t (matches? '(+ graphic) "x9!$"))
(test #t (matches? '(+ printing) "x 9"))
;; graphic is "(or alphanumeric punctuation symbol)", printing "(or graphic whitespace)": not
;; SRFI 14's char-set:graphic, which has the marks and the other numbers too.
(test #f (matches? 'graphic "\x0301;"))
(test #f (matches? 'printing "\x00BD;"))
(test #t (matches? 'graphic "\x2167;"))
(test #t (matches? '(+ hex-digit) "09afAF"))
(test #f (matches? 'hex-digit "٣"))
(test #t (matches? '(+ ascii) "abc"))
(test #f (matches? 'ascii "é"))
(test #t (matches? 'any "\x10FFFF;"))
(test #t (matches? '(+ (or alphabetic numeric punctuation whitespace white print graph cntrl
                           alphanum xdigit lower-case upper-case title-case num))
                   "a1. "))
;; 1000 characters' worth of the predicates, through the sets.
(test #t
      (let loop ((i 0))
        (or (= i 1000)
            (let* ((c (integer->char (let ((n (* i 67))) (if (<= #xD800 n #xDFFF) 0 n))))
                   (s (string c)))
              (and (eq? (char-alphabetic? c) (matches? 'alpha s))
                   (eq? (char-numeric? c) (matches? 'numeric s))
                   (eq? (char-whitespace? c) (matches? 'space s))
                   (eq? (char-upper-case? c) (matches? 'upper s))
                   (eq? (char-lower-case? c) (matches? 'lower s))
                   (loop (+ i 1)))))))

(test-end "srfi-115-api-6")
