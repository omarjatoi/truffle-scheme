;; SRFI 14, what tests/diff/srfi-14-char-sets.scm can't compare with chibi-scheme (that file's
;; header gives the SRFI's text for each).
(import (scheme base) (chibi test) (srfi 14))

(test-begin "srfi-14-departures")

;; char-set:graphic has the other numbers (category No).
(test #t (char-set<= (string->char-set "²³¹¼½¾") char-set:graphic))
(test #t (char-set-contains? char-set:printing #\x00BD))

;; char-set:full has every character, the last ones too.
(test #t (char-set-contains? char-set:full #\x10FFFE))
(test #t (char-set-contains? char-set:full #\x10FFFF))
(test 1112064 (char-set-size char-set:full))

;; string->char-set and string->char-set! take a base set.
(test "123xy" (char-set->string (string->char-set "yx" (string->char-set "123"))))
(test "123xy" (char-set->string (string->char-set! "yx" (string->char-set "123"))))

;; char-set-intersection of no sets.
(test #t (char-set= char-set:full (char-set-intersection)))

;; char-set-diff+intersection partitions its first argument.
(test '("a" "bc")
      (call-with-values
          (lambda () (char-set-diff+intersection (string->char-set "abc") (char-set #\b) (char-set #\c)))
        (lambda (d i) (list (char-set->string d) (char-set->string i)))))

(test-end "srfi-14-departures")
