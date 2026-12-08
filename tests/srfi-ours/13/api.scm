;; Tests of SRFI 13 (ours: its repository has none): every exported name, the SRFI document's
;; examples, strings beyond Latin-1, the criteria (a character, a SRFI 14 char-set, a predicate),
;; the optional start and end of each procedure that takes them, and the errors the library raises.
;; (srfi 13)'s string-map, string-for-each, string-upcase and string-downcase are its own, so this
;; imports (scheme base)'s and (scheme char)'s without them (design.md D7).
(import (except (scheme base) string-map string-for-each)
        (only (scheme char) char-upcase char-downcase char-alphabetic? char-numeric?
              char-whitespace? char-upper-case? char-ci=?)
        (scheme write)
        (chibi test)
        (only (srfi 14) char-set char-set:digit char-set:whitespace char-set:letter)
        (srfi 13))

;; A string beyond Latin-1: alpha, beta, gamma, and a character beyond the BMP.
(define greek (string #\x3B1 #\x3B2 #\x3B3 #\x1F600))

(define (error-message thunk)
  (guard (e ((error-object? e) (error-object-message e)))
    (thunk)
    'no-error))

(test-begin "srfi-13-api")

(test-group "predicates"
  (test #t (string? "abc"))
  (test #t (string-null? ""))
  (test #f (string-null? "a"))
  (test #t (string-every char-alphabetic? "abc"))
  (test #f (string-every char-alphabetic? "ab1"))
  (test #t (string-every #\a "aaa"))
  (test #t (string-every char-set:digit "123"))
  (test #t (string-every char-numeric? "a12b" 1 3))
  ;; string-every gives the last call's value; on an empty string, #t.
  (test 3 (string-every (lambda (c) (and (char-alphabetic? c) 3)) "abc"))
  (test #t (string-every char-numeric? ""))
  (test #\b (string-any (lambda (c) (and (char=? c #\b) c)) "abc"))
  (test #f (string-any char-numeric? "abc"))
  (test #t (string-any #\c "abc"))
  (test #t (string-any char-set:digit "ab3"))
  (test #f (string-any char-numeric? "a1b" 2)))

(test-group "constructors"
  (test "aaa" (make-string 3 #\a))
  (test "abc" (string #\a #\b #\c))
  (test "0123" (string-tabulate (lambda (i) (integer->char (+ i 48))) 4))
  (test "" (string-tabulate (lambda (i) #\a) 0)))

(test-group "list and string conversion"
  (test '(#\b #\c) (string->list "abcd" 1 3))
  (test "abc" (list->string '(#\a #\b #\c)))
  (test "cba" (reverse-list->string '(#\a #\b #\c)))
  (test "foo:bar:baz" (string-join '("foo" "bar" "baz") ":"))
  (test "foo:bar:baz:" (string-join '("foo" "bar" "baz") ":" 'suffix))
  (test ":foo:bar:baz" (string-join '("foo" "bar" "baz") ":" 'prefix))
  (test "foo bar" (string-join '("foo" "bar")))
  (test "" (string-join '() ":"))
  (test "" (string-join '("") ":"))
  (test "" (string-join '() ":" 'suffix))
  (test ":" (string-join '("") ":" 'suffix))
  (test "a" (string-join '("a") ":" 'strict-infix))
  (test "string-join: an empty list cannot be joined with the strict-infix grammar"
        (error-message (lambda () (string-join '() ":" 'strict-infix))))
  (test "string-join: illegal grammar" (error-message (lambda () (string-join '("a") ":" 'outfix)))))

(test-group "selection"
  (test 3 (string-length "abc"))
  (test #\b (string-ref "abc" 1))
  (test "Beta substitution" (string-copy "Beta substitution"))
  (test "eta subst" (string-copy "Beta substitution" 1 10))
  (test "substitution" (string-copy "Beta substitution" 5))
  (test "bc" (substring/shared "abcd" 1 3))
  (test "cd" (substring/shared "abcd" 2))
  (test "a12de"
        (let ((s (string-copy "abcde")))
          (string-copy! s 1 "123" 0 2)
          s))
  (test "Pete S" (string-take "Pete Szilagyi" 6))
  (test "zilagyi" (string-drop "Pete Szilagyi" 6))
  (test "rules" (string-take-right "Beta rules" 5))
  (test "Beta " (string-drop-right "Beta rules" 5))
  (test "  325" (string-pad "325" 5))
  (test "71325" (string-pad "71325" 5))
  (test "71325" (string-pad "8871325" 5))
  (test "325**" (string-pad-right "325" 5 #\*))
  (test "88713" (string-pad-right "8871325" 5))
  (test "**88" (string-pad "8871325" 4 #\* 0 2))
  (test "The outlook wasn't brilliant,"
        (string-trim-both "  The outlook wasn't brilliant,  \n\r"))
  (test "x  " (string-trim "  x  "))
  (test "  x" (string-trim-right "  x  "))
  (test "x" (string-trim-both "00x00" #\0))
  (test "x" (string-trim-both "12x34" char-set:digit))
  (test "x" (string-trim-both "12x34" char-numeric?))
  (test "b" (string-trim-both "a b c" char-whitespace? 1 4))
  ;; Fresh strings, even when nothing is taken away.
  (test #f (let ((s "abc")) (eq? s (string-trim s))))
  (test #f (let ((s "abc")) (eq? s (string-take s 3)))))

(test-group "modification"
  (test "a?c" (let ((s (make-string 3 #\a))) (string-set! s 1 #\?) (string-set! s 2 #\c) s))
  (test "a!!d" (let ((s (string-copy "abcd"))) (string-fill! s #\! 1 3) s)))

(test-group "comparison"
  (test 5 (string-compare "The cat in the hat" "abcdefgh" values values values 4 6 2 4))
  (test 'less (string-compare "abc" "abd" (lambda (i) 'less) (lambda (i) 'same) (lambda (i) 'more)))
  (test 'same (string-compare-ci "ABC" "abc" (lambda (i) 'less) (lambda (i) 'same) (lambda (i) 'more)))
  (test #t (and (string= "abc" "abc") #t))
  (test #f (string= "abc" "abd"))
  (test #t (and (string= "xabcx" "abc" 1 4) #t))
  (test #t (and (string<> "abc" "abd") #t))
  (test #f (string<> "abc" "abc"))
  (test #t (and (string< "abc" "abd") #t))
  (test #t (and (string< "ab" "abc") #t))
  (test #f (string< "abc" "abc"))
  (test #t (and (string> "b" "abc") #t))
  (test #t (and (string<= "abc" "abc") #t))
  (test #t (and (string>= "abd" "abc") #t))
  (test #t (and (string-ci= "ABC" "abc") #t))
  (test #t (and (string-ci<> "ABC" "abd") #t))
  (test #t (and (string-ci< "ABC" "abd") #t))
  (test #t (and (string-ci> "ABD" "abc") #t))
  (test #t (and (string-ci<= "ABC" "abc") #t))
  (test #t (and (string-ci>= "ABC" "abc") #t))
  (test #t (and (string-ci= greek (string #\x391 #\x392 #\x393 #\x1F600)) #t))
  ;; Strings string= (string-ci=) hash alike, below the bound.
  (test (string-hash "abc" 1000) (string-hash (string-copy "abc") 1000))
  (test (string-hash "bc") (string-hash "abcd" 0 1 3))
  (test (string-hash-ci "ABC" 1000) (string-hash-ci "abc" 1000))
  (test (string-hash-ci greek) (string-hash-ci (string #\x391 #\x392 #\x393 #\x1F600)))
  (test #t (< -1 (string-hash greek 7) 7))
  (test #t (exact-integer? (string-hash "abc")))
  (test #t (>= (string-hash "abc") 0))
  (test #t (< -1 (string-hash "abc" (expt 10 30)) (expt 10 30)))
  (test "string-hash: argument 2 is not a non-negative exact integer"
        (error-message (lambda () (string-hash "abc" -1)))))

(test-group "prefixes and suffixes"
  (test 2 (string-prefix-length "abcd" "abxy"))
  (test 0 (string-prefix-length "" "abc"))
  (test 2 (string-prefix-length "xbcd" "bc" 1))
  (test 2 (string-suffix-length "xyzcd" "abcd"))
  (test 1 (string-suffix-length "abcd" "cd" 0 3 0 1))
  (test 3 (string-prefix-length-ci "ABCd" "abcD" 0 3))
  (test 4 (string-suffix-length-ci "ABCD" "xabcd"))
  (test 3 (string-prefix-length greek (string #\x3B1 #\x3B2 #\x3B3 #\a)))
  (test #t (string-prefix? "ab" "abc"))
  (test #f (string-prefix? "abc" "ab"))
  (test #t (string-prefix? "" "abc"))
  (test #t (string-prefix? "xab" "abc" 1))
  (test #t (string-suffix? "bc" "abc"))
  (test #f (string-suffix? "ab" "abc"))
  (test #t (string-suffix? "bc" "abcx" 0 2 0 3))
  (test #t (string-prefix-ci? "AB" "abc"))
  (test #t (string-suffix-ci? "BC" "abc"))
  (test #t (string-suffix? (string #\x1F600) greek)))

(test-group "searching"
  (test 2 (string-index "abcd" #\c))
  (test 3 (string-index "ab1d" #\d))
  (test 2 (string-index "ab1d" char-numeric?))
  (test 2 (string-index "ab1d" char-set:digit))
  (test #f (string-index "abcd" #\c 3))
  (test 4 (string-index "abcabc" #\b 2))
  (test 2 (string-index greek #\x3B3))
  (test 4 (string-index-right "abcabc" #\b))
  (test 1 (string-index-right "abcabc" #\b 0 3))
  (test #f (string-index-right "abc" char-numeric?))
  (test 2 (string-skip "  abc" #\space))
  (test 2 (string-skip "  abc" char-set:whitespace))
  (test #f (string-skip "   " char-whitespace?))
  (test 2 (string-skip-right "abc  " char-whitespace?))
  (test #f (string-skip-right "abc" char-alphabetic?))
  (test 2 (string-count "banana" #\n))
  (test 3 (string-count "a1b2c3" char-numeric?))
  (test 1 (string-count "a1b2c3" char-set:digit 2 4))
  (test 15 (string-contains "eek -- what a geek." "ee" 12 18))
  (test 0 (string-contains "abc" ""))
  (test #f (string-contains "abc" "abcd"))
  (test 6 (string-contains "abcabcabd" "abd"))
  (test 3 (string-contains "aaaab" "ab"))
  (test 1 (string-contains greek (string #\x3B2 #\x3B3)))
  (test #f (string-contains "abcabc" "bc" 2 4))
  (test 4 (string-contains "abcabc" "bcx" 2 6 0 2))
  (test 2 (string-contains-ci "xxABCx" "abc"))
  (test 1 (string-contains-ci greek (string #\x392 #\x393))))

(test-group "alphabetic case mapping"
  (test "--Capitalize This Sentence." (string-titlecase "--capitalize tHIS sentence."))
  (test "See Spot Run. See Nix Run." (string-titlecase "see Spot run. see Nix run."))
  (test "3Com Makes Routers." (string-titlecase "3com makes routers."))
  (test "Easy Fried Chicken" (string-titlecase "greasy fried chicken" 2))
  (test "ABC" (string-upcase "abc"))
  (test "BC" (string-upcase "abcd" 1 3))
  (test "abc" (string-downcase "ABC"))
  (test "bc" (string-downcase "ABCD" 1 3))
  (test (string #\x391 #\x392) (string-upcase (string #\x3B1 #\x3B2)))
  (test "aBCd" (let ((s (string-copy "abcd"))) (string-upcase! s 1 3) s))
  (test "Abcd" (let ((s (string-copy "ABCD"))) (string-downcase! s 1) s))
  (test "Hello World" (let ((s (string-copy "hELLO wORLD"))) (string-titlecase! s) s)))

(test-group "reverse and append"
  (test ".able was I ere I saw elbA" (string-reverse "Able was I ere I saw elba."))
  (test "cb" (string-reverse "abcd" 1 3))
  (test (string #\x1F600 #\x3B3 #\x3B2 #\x3B1) (string-reverse greek))
  (test "adcb" (let ((s (string-copy "abcd"))) (string-reverse! s 1) s))
  (test "abcd" (string-append "ab" "cd"))
  (test "abcdef" (string-concatenate '("ab" "cd" "ef")))
  (test "" (string-concatenate '()))
  (test "abcd" (string-concatenate/shared '("ab" "" "cd")))
  (test "abcd" (string-append/shared "ab" "cd"))
  (test "Hello, I must be going."
        (string-concatenate-reverse '(" must be" "Hello, I") " going.XXXX" 7))
  (test "cdab" (string-concatenate-reverse '("ab" "cd")))
  (test "cdabx" (string-concatenate-reverse/shared '("ab" "cd") "x"))
  (test #f (let ((s "abc")) (eq? s (string-concatenate-reverse (list s))))))

(test-group "fold, unfold and map"
  (test "ABC" (string-map char-upcase "abc"))
  (test "BC" (string-map char-upcase "abcd" 1 3))
  (test "aBCd" (let ((s (string-copy "abcd"))) (string-map! char-upcase s 1 3) s))
  (test '(#\c #\b #\a) (string-fold cons '() "abc"))
  (test '(#\c #\b) (string-fold cons '() "abcd" 1 3))
  (test '(#\a #\b #\c) (string-fold-right cons '() "abc"))
  (test 3 (string-fold (lambda (c n) (if (char-upper-case? c) (+ n 1) n)) 0 "AbCdE"))
  (test "hello" (string-unfold null? car cdr '(#\h #\e #\l #\l #\o)))
  (test "hi hello" (string-unfold null? car cdr '(#\h #\e #\l #\l #\o) "hi "))
  (test "hi hello ho" (string-unfold null? car cdr '(#\h #\e #\l #\l #\o) "hi " (lambda (x) " ho")))
  (test "olleh" (string-unfold-right null? car cdr '(#\h #\e #\l #\l #\o)))
  (test "ho olleh hi"
        (string-unfold-right null? car cdr '(#\h #\e #\l #\l #\o) " hi" (lambda (x) "ho ")))
  (test "dcba" (let ((out '()))
                 (string-for-each (lambda (c) (set! out (cons c out))) "abcd")
                 (list->string out)))
  (test "cb" (let ((out '()))
               (string-for-each (lambda (c) (set! out (cons c out))) "abcd" 1 3)
               (list->string out)))
  (test '(3 2 1) (let ((out '()))
                   (string-for-each-index (lambda (i) (set! out (cons i out))) "abcd" 1)
                   out)))

(test-group "replicate and rotate"
  (test "cdefab" (xsubstring "abcdef" 2))
  (test "efabcd" (xsubstring "abcdef" -2))
  (test "abcabca" (xsubstring "abc" 0 7))
  (test "cdc" (xsubstring "abcdef" 0 3 2 4))
  (test "" (xsubstring "" 0 0))
  (test "xsubstring: cannot replicate an empty (sub)string"
        (error-message (lambda () (xsubstring "" 0 1))))
  (test "xcdcd" (let ((s (make-string 5 #\x))) (string-xcopy! s 1 "abcd" 2 6 2 4) s)))

(test-group "insertion and parsing"
  (test "The miserable perl programmer endured daily ridicule."
        (string-replace "The TCL programmer endured daily ridicule."
                        "another miserable perl drone" 4 7 8 22))
  (test "It's lots of fun to code it up in Scheme."
        (string-replace "It's easy to code it up in Scheme." "lots of fun" 5 9))
  (test "It's really easy to code it up in Scheme."
        (string-replace "It's easy to code it up in Scheme." "really " 5 5))
  (test '("Help" "make" "programs" "run," "run," "RUN!")
        (string-tokenize "Help make programs run, run, RUN!"))
  (test '("Help" "make" "programs" "run" "run" "RUN") (string-tokenize "Help make programs run, run, RUN!"
                                                                       char-set:letter))
  (test '("make") (string-tokenize "Help make programs" char-set:letter 4 10)))

(test-group "filtering and deleting"
  (test "abc" (string-filter char-alphabetic? "a1b2c3"))
  (test "aaa" (string-filter #\a "banana"))
  (test "123" (string-filter char-set:digit "a1b2c3"))
  (test "bnn" (string-delete #\a "banana"))
  (test "abc" (string-delete char-numeric? "a1b2c3"))
  (test "b" (string-delete char-set:digit "a1b2c3" 1 3))
  (test "string-delete: criterion is not a char, char-set or predicate"
        (error-message (lambda () (string-delete 1 "abc")))))

(test-group "low-level procedures"
  (test '(1 3) (call-with-values (lambda () (string-parse-final-start+end 'p "abcd" '(1 3))) list))
  (test '((x) 1 3) (call-with-values (lambda () (string-parse-start+end 'p "abcd" '(1 3 x))) list))
  (test '(0 4) (let-string-start+end (start end) 'p "abcd" '() (list start end)))
  (test #t (substring-spec-ok? "abc" 0 3))
  (test #f (substring-spec-ok? "abc" 2 1))
  (test "abc" (begin (check-substring-spec 'p "abc" 0 3) "abc"))
  (test "p: illegal substring" (error-message (lambda () (check-substring-spec 'p "abc" 0 4))))
  (test '#(-1 0 0) (make-kmp-restart-vector "abd"))
  (test 1 (kmp-step "abd" (make-kmp-restart-vector "abd") #\a 0 char=? 0))
  (test -5 (string-kmp-partial-search "abd" (make-kmp-restart-vector "abd") "xxabd" 0)))

(test-group "errors"
  (test "string-index: illegal substring end" (error-message (lambda () (string-index "abc" #\a 0 4))))
  (test "string-index: illegal substring start" (error-message (lambda () (string-index "abc" #\a 4))))
  (test "string-pad: not a string" (error-message (lambda () (string-pad 'abc 3))))
  (test "string-index: criterion is not a char, char-set or predicate"
        (error-message (lambda () (string-index "abc" "a"))))
  (test "string-contains: argument 2 is not a string" (error-message (lambda () (string-contains "abc" #\a))))
  (test "string-prefix?: argument 3 is not an index from 0 to 2"
        (error-message (lambda () (string-prefix? "ab" "abc" 3)))))

(test-group "long strings"
  ;; A million characters, wide ones among them: the searches are loops, not recursions
  ;; (AGENTS.md rule 4), and the search is linear however the pattern repeats.
  (let* ((n 1000000)
         (long (string-append (make-string n #\a) "b"))
         (wide (string-append (make-string n #\x3B1) (string #\x1F600))))
    (test (- n 1) (string-contains long "ab"))
    (test (- n 1000) (string-contains long (string-append (make-string 1000 #\a) "b") (- n 2000)))
    (test (- n 1) (string-contains-ci wide (string #\x391 #\x1F600)))
    (test n (string-index long #\b))
    (test n (string-skip wide #\x3B1))
    (test n (string-prefix-length long (make-string (+ n 5) #\a)))
    (test (+ n 1) (string-suffix-length wide wide))
    (test #t (string-prefix? long (string-append long "c")))
    (test (string-hash long 1000) (string-hash (string-copy long) 1000))
    (test (+ n 1) (string-length (string-reverse long)))
    (test n (string-count long #\a))
    (test (- (* 2 n) 1) (string-length (string-join (make-list n "a") ":")))
    (test n (length (string-tokenize (string-join (make-list n "a") " "))))
    (test (* 3 n) (string-length (xsubstring "abc" 0 (* 3 n))))
    (test (+ n 1) (string-length (string-concatenate (make-list (+ n 1) "x"))))))

(test-end "srfi-13-api")
