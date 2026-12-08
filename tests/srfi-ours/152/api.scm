;; Tests of SRFI 152 (ours), beside its repository's chibi-test.scm: what that file leaves out (the
;; optional starts and ends, string-contains-right, the unfolders' characters, string-split's
;; grammars and limit), strings beyond Latin-1, long strings, and the errors the library raises.
;; Its R7RS procedures are R7RS's, so this imports (scheme base) and (scheme char) whole beside it
;; (design.md D7, D21).
(import (scheme base) (scheme char) (scheme write) (chibi test) (srfi 152))

(define greek (string #\x3B1 #\x3B2 #\x3B3 #\x1F600))

(define (error-message thunk)
  (guard (e ((error-object? e) (error-object-message e)))
    (thunk)
    'no-error))

(define (span->list proc . args)
  (call-with-values (lambda () (apply proc args)) list))

(test-begin "srfi-152-api")

(test-group "R7RS's procedures"
  ;; One binding each with (scheme base)'s: string-map gives characters, as R7RS's does.
  (test "bcd" (string-map (lambda (c) (integer->char (+ 1 (char->integer c)))) "abc"))
  (test "ab" (string-map (lambda (a b) (if (char<? a b) a b)) "ab" "xd"))
  (test #t (string=? "abc" "abc" "abc"))
  (test #t (string-ci<? "ABC" "abd"))
  (test "abc" (string-copy "xabcx" 1 4))
  (test "a!!d" (let ((s (string-copy "abcd"))) (string-fill! s #\! 1 3) s)))

(test-group "constructors"
  (test "xhi!" (string-unfold null? car cdr '(#\h #\i) #\x (lambda (x) #\!)))
  (test "hhii" (string-unfold null? (lambda (l) (string (car l) (car l))) cdr '(#\h #\i)))
  (test "!ihx" (string-unfold-right null? car cdr '(#\h #\i) #\x (lambda (x) "!")))
  (test "string-unfold: the mapper's result is not a character or string"
        (error-message (lambda () (string-unfold null? (lambda (l) 1) cdr '(#\a))))))

(test-group "searching"
  (test 3 (string-contains-right "abcabc" "abc"))
  (test 0 (string-contains-right "abcabc" "abc" 0 5))
  (test 6 (string-contains-right "abcabc" ""))
  (test 4 (string-contains-right "abcabc" "" 1 4))
  (test #f (string-contains-right "abc" "abcd"))
  (test 4 (string-contains-right "abcabc" "xbc" 0 6 1 3))
  (test 1 (string-contains-right greek (string #\x3B2 #\x3B3)))
  (test 2 (string-contains greek (string #\x3B3)))
  (test #f (string-index "abc" char-numeric?))
  (test 1 (string-index-right "abc" char-alphabetic? 0 2))
  (test "bc" (string-take-while "abc12" char-alphabetic? 1))
  (test "abc" (string-take-while-right "abc12" char-alphabetic? 0 3))
  (test "c" (string-take-while-right "ab1c2" char-alphabetic? 0 4))
  (test "12" (string-drop-while "abc12" char-alphabetic? 1))
  (test "" (string-drop-while-right "abc12" char-alphabetic? 0 1))
  (test "bc1" (string-drop-while-right "abc1d" char-alphabetic? 1))
  (test "" (string-drop-while "abc" char-alphabetic?))
  (test "abc" (string-take-while "abc" char-alphabetic?))
  (test '("bc" "12") (span->list string-span "abc12" char-alphabetic? 1))
  (test '("" "abc") (span->list string-span "abc" char-numeric?))
  (test '("bc" "1") (span->list string-break "abc12" char-numeric? 1 4))
  (test '("abc" "") (span->list string-break "abc" char-numeric?))
  ;; Fresh strings, even when the whole string is the result.
  (test #f (let ((s "abc")) (eq? s (string-take-while s char-alphabetic?))))
  (test #f (let ((s "abc")) (eq? s (string-drop-while s char-numeric?))))
  (test #f (let ((s "abc")) (eq? s (string-pad s 3)))))

(test-group "replication and splitting"
  (test "abcabca" (string-replicate "abc" 0 7))
  (test "efabcd" (string-replicate "abcdef" -2 4))
  (test "dede" (string-replicate "abcdef" 0 4 3 5))
  (test "string-replicate: cannot replicate an empty (sub)string"
        (error-message (lambda () (string-replicate "" 0 1))))
  (test '("abc" "def" "g") (string-segment "abcdefg" 3))
  (test '() (string-segment "" 3))
  (test "string-segment: bad argument" (error-message (lambda () (string-segment "abc" 0))))
  (test '("a" "b" "" "c") (string-split "a,b,,c" ","))
  (test '("" "a" "b") (string-split ",a,b" ","))
  (test '("a" "b") (string-split ",a,b" "," 'prefix))
  (test '("a" "b") (string-split "a,b," "," 'suffix))
  (test '("a" "b" "") (string-split "a,b," "," 'infix))
  (test '() (string-split "" ","))
  (test "string-split: an empty string cannot be split with the strict-infix grammar"
        (error-message (lambda () (string-split "" "," 'strict-infix))))
  (test '("a" "b,c") (string-split "a,b,c" "," 'infix 1))
  (test '("a" "b" "c") (string-split "a,b,c" "," 'infix #f))
  (test '("b" "c") (string-split "a,b,c" "," 'infix #f 2))
  (test '("b") (string-split "a,b,c" "," 'infix #f 2 3))
  (test '("a" "b" "c") (string-split "abc" ""))
  (test '("a" "bc") (string-split "abc" "" 'infix 1))
  (test '("a" "b") (string-split "a::b" "::"))
  (test (list (string #\x3B1) (string #\x3B3 #\x1F600)) (string-split greek (string #\x3B2)))
  (test "string-split: grammar is not infix, strict-infix, prefix or suffix"
        (error-message (lambda () (string-split "a" "," 'outfix))))
  (test "string-split: limit is not a non-negative exact integer or #f"
        (error-message (lambda () (string-split "a" "," 'infix -1)))))

(test-group "long strings"
  (let* ((n 1000000)
         (long (string-append (make-string n #\a) "b")))
    (test 0 (string-contains-right long "a" 0 1))
    (test (- n 1) (string-contains-right long "ab"))
    (test n (string-length (string-take-while long (lambda (c) (char=? c #\a)))))
    (test n (length (string-split (make-string (- n 1) #\,) ",")))
    (test (+ n 1) (length (string-split long "")))
    (test (/ n 10) (length (string-segment (make-string n #\a) 10)))
    (test n (string-length (string-unfold zero? (lambda (i) #\a) (lambda (i) (- i 1)) n)))))

(test-end "srfi-152-api")
