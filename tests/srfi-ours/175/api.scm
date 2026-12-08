;; Tests of SRFI 175 (ours), beside its own tests.scm (checks.scm counts its checks) and
;; examples.scm: the SRFI document's examples, every exported name with characters and integers,
;; ASCII and not, and ascii-mirror-bracket on integers that are no characters, which the sample
;; implementation passed to integer->char (175/175.scm says what changed).
(import (scheme base) (scheme char) (chibi test) (srfi 175))

(test-begin "srfi-175-api")

;; The document's examples.
(define (my-upcase char) (or (ascii-lower-case-value char #x41 26) char))
(define (my-downcase char) (or (ascii-upper-case-value char #x61 26) char))
(define (parse-hex-digit char)
  (or (ascii-digit-value char 10)
      (ascii-lower-case-value char 10 6)
      (ascii-upper-case-value char 10 6)))
(define (quote-hex-digit n) (or (ascii-nth-digit n) (ascii-nth-lower-case (- n 10))))
(define (caesar-char rot char)
  (cond ((ascii-lower-case-value char rot 26) => ascii-nth-lower-case)
        ((ascii-upper-case-value char rot 26) => ascii-nth-upper-case)
        (else char)))
(define (caesar rot s) (list->string (map (lambda (c) (caesar-char rot c)) (string->list s))))

(test #x41 (my-upcase (char->integer #\a)))
(test #x61 (my-downcase (char->integer #\A)))
(test '(0 9 10 15 10 15 #f) (map parse-hex-digit (string->list "09afAFg")))
(test "0123456789abcdef" (list->string (map quote-hex-digit '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15))))
(test "Uryyb, Jbeyq!" (caesar 13 "Hello, World!"))
(test "Hello, World!" (caesar -13 (caesar 13 "Hello, World!")))

(test-group "predicates"
  (test '(#t #t #f #f #f) (map ascii-codepoint? (list 0 #x7F #x80 -1 #\a)))
  (test '(#t #f #f) (map ascii-bytevector? (list (bytevector 0 #x7F) (bytevector #x80) "a")))
  (test '(#t #f #f) (map ascii-char? (list #\a #\λ 97)))
  (test '(#t #f #f) (map ascii-string? (list "abc" "aλ" #\a)))
  (test '(#t #t #f #f) (map ascii-control? (list #\x0 #x7F #\space #\λ)))
  (test '(#t #f #f) (map ascii-non-control? (list #\a #\tab #\λ)))
  (test '(#t #t #f #f) (map ascii-whitespace? (list #\space #\x0D #\x85 #\x3000)))
  (test '(#t #t #f) (map ascii-space-or-tab? (list #\space #\tab #\newline)))
  (test '(#t #t #f #f) (map ascii-other-graphic? (list #\! #\~ #\a #\x00A1)))
  (test '(#t #f #f) (map ascii-upper-case? (list #\A #\a #\x00C0)))
  (test '(#t #f #f) (map ascii-lower-case? (list #\a #\A #\x00E0)))
  (test '(#t #t #f #f) (map ascii-alphabetic? (list #\a #\Z #\1 #\λ)))
  (test '(#t #t #f) (map ascii-alphanumeric? (list #\a #\1 #\_)))
  (test '(#t #f #f) (map ascii-numeric? (list #\5 #\a #\x0663))))

(test-group "values and transformations"
  (test 7 (ascii-digit-value #\7 10))
  (test #f (ascii-digit-value #\8 8))
  (test #f (ascii-digit-value #\x0663 10))
  (test 12 (ascii-upper-case-value #\C 10 26))
  (test 2 (ascii-lower-case-value (char->integer #\c) 0 26))
  (test '(#\0 #\9 #f #f) (map ascii-nth-digit '(0 9 10 -1)))
  (test '(#\A #\Z #\A #\Z) (map ascii-nth-upper-case '(0 25 26 -1)))
  (test '(#\a #\z #\a #\z) (map ascii-nth-lower-case '(0 25 26 -1)))
  (test '(#\A #\A #\1 #\λ #x41 #x80) (map ascii-upcase (list #\a #\A #\1 #\λ #x61 #x80)))
  (test '(#\a #\a #\1 #\Λ #x61 #x80) (map ascii-downcase (list #\A #\a #\1 #\Λ #x41 #x80)))
  (test '(#\@ #\A #\? #f #x5F #f) (map ascii-control->graphic (list #\x0 #\x1 #\x7F #\a #x1F #x20)))
  (test '(#\x0 #\x1 #\x7F #f #x1F #f) (map ascii-graphic->control (list #\@ #\A #\? #\a #x5F #x60))))

(test-group "brackets"
  (test '(#\) #\( #\] #\[ #\} #\{ #\> #\< #f)
        (map ascii-mirror-bracket (string->list "()[]{}<>a")))
  (test '(#x29 #x28 #f) (map ascii-mirror-bracket (list #x28 #x29 #x61)))
  ;; Integers that are no ASCII code point, characters or not.
  (test '(#f #f #f #f) (map ascii-mirror-bracket (list -1 #xD800 #x110000 #x3008))))

(test-group "comparisons"
  (test #t (ascii-ci=? #\a #\A))
  (test #t (ascii-ci=? #x61 #\A))
  (test #f (ascii-ci=? #\x00E0 #\x00C0))
  (test #t (ascii-ci<? #\a #\B))
  (test #t (ascii-ci>? #\A #\_))
  (test #t (ascii-ci<=? #\a #\A))
  (test #t (ascii-ci>=? #\b #\A))
  (test #t (ascii-string-ci=? "Hello" "hELLO"))
  (test #f (ascii-string-ci=? "Hello" "Hell"))
  (test #t (ascii-string-ci<? "" "a"))
  (test #t (ascii-string-ci<? "abc" "ABD"))
  (test #t (ascii-string-ci>? "b" "A"))
  (test #t (ascii-string-ci<=? "abc" "ABC"))
  (test #t (ascii-string-ci>=? "abd" "ABC"))
  (test #f (ascii-string-ci=? "\x00E0;" "\x00C0;")))

(test-end "srfi-175-api")
