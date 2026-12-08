;; Tests of SRFI 130 (ours), beside its repository's srfi-130-test.scm (checks.scm runs it): its
;; cursors on strings beyond Latin-1, the searches' cursors when nothing matches, characters and
;; char-sets as predicates, the names that are R7RS's, long strings, and the errors the library
;; raises. Its R7RS procedures are R7RS's, so this imports (scheme base) beside it, less the two
;; that SRFI 13's kernel defines (design.md D7).
(import (except (scheme base) string-map string-for-each)
        (only (scheme char) char-alphabetic? char-numeric? char-whitespace?)
        (scheme write)
        (chibi test)
        (only (srfi 14) char-set:digit)
        (srfi 130))

(define greek (string #\x3B1 #\x3B2 #\x3B3 #\x1F600))

(define (error-message thunk)
  (guard (e ((error-object? e) (error-object-message e)))
    (thunk)
    'no-error))

(test-begin "srfi-130-api")

(test-group "cursors"
  ;; A cursor is an index.
  (test #t (string-cursor? 0))
  (test #f (string-cursor? -1))
  (test #f (string-cursor? 1.0))
  (test 0 (string-cursor-start greek))
  (test 4 (string-cursor-end greek))
  (test #\x1F600 (string-ref/cursor greek (string-cursor-prev greek (string-cursor-end greek))))
  (test 2 (string-cursor-forward greek 0 2))
  (test 1 (string-cursor-back greek 3 2))
  (test 3 (string-cursor-diff greek 1 4))
  (test 2 (string-cursor->index greek 2))
  (test 2 (string-index->cursor greek 2))
  (test #t (string-cursor<? 0 1))
  (test #t (string-cursor>=? 1 1))
  (test "string-cursor-next: not a cursor of the string"
        (error-message (lambda () (string-cursor-next "abc" 3))))
  (test "string-cursor-prev: not a cursor of the string"
        (error-message (lambda () (string-cursor-prev "abc" 0))))
  (test "string-cursor-forward: not a cursor of the string"
        (error-message (lambda () (string-cursor-forward "abc" 2 2))))
  (test "string-cursor->index: not a cursor of the string"
        (error-message (lambda () (string-cursor->index "abc" 4)))))

(test-group "conversion and selection"
  (test (string #\x3B2 #\x3B3) (substring/cursors greek 1 3))
  (test (string #\x3B3 #\x1F600) (string-copy/cursors greek 2))
  (test '(#\b #\c) (string->list/cursors "abcd" 1 3))
  (test #(#\b #\c) (string->vector/cursors "abcd" 1 3))
  (test "a-b" (string-join '("a" "b") "-"))
  (test "cba" (reverse-list->string '(#\a #\b #\c))))

(test-group "chibi-scheme's departures (tests/diff/srfi-130-cursors.scm)"
  (test #\c (string-every (lambda (c) (and (char-alphabetic? c) c)) "abc" 1 3))
  (test #(#\c #\a) (string->vector/cursors "abcabc" 2 4))
  (test "foo bar baz" (string-join '("foo" "bar" "baz"))))

(test-group "searching"
  ;; A cursor whatever happens: the end, or the start, when nothing matches.
  (test 3 (string-index "abc" char-numeric?))
  (test 2 (string-index "abc" char-numeric? 1 2))
  (test 1 (string-index "abc" #\b))
  (test 2 (string-index "ab1" char-set:digit))
  (test 0 (string-index-right "abc" char-numeric?))
  (test 1 (string-index-right "abc" char-numeric? 1 3))
  (test 3 (string-index-right "abcb" #\c))
  (test 3 (string-skip "   x" #\space))
  (test 4 (string-skip "    " char-whitespace?))
  (test 1 (string-skip-right "x   " char-whitespace?))
  (test 0 (string-skip-right "    " char-whitespace?))
  (test 3 (string-index greek #\x1F600 1))
  (test 1 (string-contains greek (string #\x3B2)))
  (test #f (string-contains "abc" "d"))
  (test 3 (string-contains-right "abcabc" "abc"))
  (test #f (string-contains-right "abc" "d")))

(test-group "the whole string"
  (test '(3 2 1) (let ((out '()))
                   (string-for-each-cursor (lambda (c) (set! out (cons c out))) "abcd" 1)
                   out))
  (test '(#\a #\b) (let ((out '()))
                     (string-for-each-cursor (lambda (c) (set! out (cons (string-ref "abcd" c) out)))
                                             "abcd" 0 2)
                     (reverse out)))
  (test "abcabca" (string-replicate "abc" 0 7))
  (test '("a" "b") (string-split "a b" " "))
  (test "bnn" (string-remove (lambda (c) (char=? c #\a)) "banana"))
  (test "aaa" (string-filter (lambda (c) (char=? c #\a)) "banana"))
  (test 3 (string-count "banana" (lambda (c) (char=? c #\a))))
  (test "abXYde" (string-replace "abcde" "XY" 2 3))
  (test "cba" (string-reverse "abc"))
  (test "cdab" (string-concatenate-reverse '("ab" "cd")))
  (test '(#\c #\b #\a) (string-fold cons '() "abc"))
  (test '(#\a #\b #\c) (string-fold-right cons '() "abc")))

(test-group "long strings"
  (let* ((n 1000000)
         (long (string-append (make-string n #\a) "b")))
    (test n (string-index long #\b))
    (test 0 (string-index-right long #\c))
    (test n (string-skip long #\a 0 (+ n 1)))
    (test n (string-skip long #\a 0 n))
    (test (- n 1) (string-contains long "ab"))
    (test (- n 1) (string-contains-right long "ab"))
    (test n (let ((count 0))
              (string-for-each-cursor (lambda (c) (set! count (+ count 1))) long 1)
              count))))

(test-end "srfi-130-api")
