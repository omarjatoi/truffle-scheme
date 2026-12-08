;; SRFI 14 against chibi-scheme's: every procedure it exports, on the examples of the SRFI's
;; document and a few more, n-ary forms and optional arguments included, and the standard sets
;; within Latin-1. What SRFI 14 leaves to the implementation is left out: the order in which a
;; set's characters are listed, folded or visited (results are sorted, or are sets), the value
;; char-set-every and char-set-any give for true, the hash, and what the linear-update (!)
;; procedures do to their arguments (only their results are printed). So are the standard sets
;; beyond Latin-1, where the two follow different Unicode versions (ours the JDK's, as (scheme
;; char) does, design.md D9).
;;
;; Five departures of chibi's are left out, which tests/srfi-ours/14/departures.scm checks of ours:
;; - its char-set:graphic leaves out the other numbers (category No: ² ³ ¹ ¼ ½ ¾ in Latin-1),
;;   where SRFI 14's Post-finalization note 1 defines it as "category L* + category N* + category
;;   M* + category S* + category P*" (contrib/unicode-2019/CharsetDefs.html);
;; - its char-set:full leaves out #\x10FFFE and #\x10FFFF, where SRFI 14's "Contains all
;;   characters";
;; - its string->char-set takes no base set, where SRFI 14's is "string->char-set s [base-cs]";
;; - its char-set-intersection of no sets is an error, where SRFI 14 has "(char-set-intersection)
;;   => char-set:full";
;; - its char-set-diff+intersection of three or more sets gives the intersection of all of them,
;;   where SRFI 14's is "(char-set-intersection cs1 (char-set-union cs2 ...))".
(import (scheme base) (scheme char) (scheme write) (srfi 14))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; A set as the sorted string of its characters, and one within Latin-1.
(define (chars cs) (list->string (char-set->list cs)))
(define latin-1 (ucs-range->char-set 0 256))
(define (latin-1-chars cs) (chars (char-set-intersection cs latin-1)))
(define (sorted-list chars) (char-set->list (list->char-set chars)))

;; Predicates and comparison
(show (map char-set? (list char-set:empty (char-set #\a) "a" #\a 5)))
(show (char-set=))
(show (char-set= (char-set #\a #\b) (string->char-set "ba") (list->char-set '(#\b #\a #\a))))
(show (char-set= (char-set #\a) (char-set #\a) (char-set #\b)))
(show (char-set<=))
(show (char-set<= (char-set #\a) (char-set #\a #\b) char-set:letter char-set:full))
(show (char-set<= (char-set #\a #\b) (char-set #\a)))
(show (= (char-set-hash (char-set #\a #\b) 97) (char-set-hash (string->char-set "ba") 97)))
(show (< -1 (char-set-hash char-set:graphic 100) 100))

;; Iterating
(show (let ((cs (string->char-set "cab")))
        (let lp ((cur (char-set-cursor cs)) (ans '()))
          (if (end-of-char-set? cur)
              (sorted-list ans)
              (lp (char-set-cursor-next cs cur) (cons (char-set-ref cs cur) ans))))))
(show (end-of-char-set? (char-set-cursor char-set:empty)))
(show (char-set-fold (lambda (c n) (+ n (char->integer c))) 0 (string->char-set "abc")))
(show (sorted-list (char-set-fold cons '() (string->char-set "hello"))))
(show (chars (char-set-unfold null? car cdr '(#\a #\e #\i #\o #\u #\u #\u))))
(show (chars (char-set-unfold null? car cdr '(#\a #\e) (string->char-set "0123"))))
(show (chars (char-set-unfold! null? car cdr '(#\a #\e) (string->char-set "0123"))))
(show (chars (char-set-unfold (lambda (i) (> i 105)) integer->char (lambda (i) (+ i 1)) 97)))
(show (let ((n 0))
        (char-set-for-each (lambda (c) (set! n (+ n (char->integer c)))) (string->char-set "xyz"))
        n))
(show (chars (char-set-map char-upcase (string->char-set "aeiou"))))
(show (chars (char-set-map (lambda (c) #\x) (string->char-set "aeiou"))))

;; Creating
(show (chars (char-set-copy (string->char-set "aeiou"))))
(show (chars (char-set #\x #\y #\x)))
(show (chars (char-set)))
(show (chars (list->char-set '(#\x #\y))))
(show (chars (list->char-set '(#\x #\y) (string->char-set "12345"))))
(show (chars (list->char-set! '(#\x #\y) (string->char-set "12345"))))
(show (chars (string->char-set "ioeauaiii")))
(show (chars (char-set-filter char-upper-case? (string->char-set "aBcDe"))))
(show (chars (char-set-filter char-upper-case? (string->char-set "aBcDe") (char-set #\z))))
(show (chars (char-set-filter! char-upper-case? (string->char-set "aBcDe") (char-set #\z))))
(show (chars (ucs-range->char-set 97 103)))
(show (chars (ucs-range->char-set 97 103 #t (string->char-set "12345"))))
(show (chars (ucs-range->char-set! 97 103 #f (string->char-set "12345"))))
(show (chars (ucs-range->char-set 97 97)))
(show (chars (->char-set "abba")))
(show (chars (->char-set #\x)))
(show (chars (->char-set (char-set #\y))))

;; Querying
(show (char-set->list (string->char-set "a")))
(show (char-set->string (string->char-set "a")))
(show (string-length (char-set->string (string->char-set "hello"))))
(show (char-set-size (string->char-set "hello")))
(show (char-set-size char-set:empty))
(show (char-set-count char-upper-case? (string->char-set "aBcDe")))
(show (char-set-count char-upper-case? char-set:ascii))
(show (map (lambda (c) (char-set-contains? (string->char-set "xyz") c)) (list #\x #\a)))
(show (if (char-set-every char-lower-case? (string->char-set "abcd")) #t #f))
(show (char-set-every char-lower-case? (string->char-set "abcD")))
(show (if (char-set-every char-lower-case? char-set:empty) #t #f))
(show (if (char-set-any char-lower-case? (string->char-set "ABCd")) #t #f))
(show (char-set-any char-lower-case? (string->char-set "ABCD")))
(show (char-set-any char-lower-case? char-set:empty))

;; Algebra
(show (chars (char-set-adjoin (string->char-set "123") #\x #\a)))
(show (chars (char-set-adjoin! (string->char-set "123") #\x #\a)))
(show (chars (char-set-delete (string->char-set "123") #\2 #\a #\2)))
(show (chars (char-set-delete! (string->char-set "123") #\2 #\a #\2)))
(show (chars (char-set-intersection char-set:hex-digit (char-set-complement char-set:digit))))
(show (chars (char-set-intersection! (char-set-complement! (string->char-set "0123456789"))
                                     char-set:hex-digit)))
(show (chars (char-set-union char-set:hex-digit (string->char-set "abcdefghijkl"))))
(show (chars (char-set-union! (string->char-set "abcdefghijkl") char-set:hex-digit)))
(show (chars (char-set-union (string->char-set "ab") (string->char-set "cd") (string->char-set "ae"))))
(show (chars (char-set-union)))
(show (chars (char-set-intersection (string->char-set "abc") (string->char-set "bcd") (string->char-set "cde"))))
(show (chars (char-set-difference (string->char-set "abcdefghijklmn") char-set:hex-digit)))
(show (chars (char-set-difference! (string->char-set "abcdefghijklmn") char-set:hex-digit)))
(show (chars (char-set-difference (string->char-set "abcdef") (string->char-set "a") (string->char-set "f"))))
(show (chars (char-set-difference (string->char-set "abc"))))
(show (chars (char-set-xor (string->char-set "0123456789") char-set:hex-digit)))
(show (chars (char-set-xor! (string->char-set "0123456789") char-set:hex-digit)))
(show (chars (char-set-xor (string->char-set "ab") (string->char-set "bc") (string->char-set "cd"))))
(show (chars (char-set-xor)))
(show (call-with-values
          (lambda () (char-set-diff+intersection char-set:hex-digit char-set:letter))
        (lambda (d i) (list (chars d) (chars i)))))
(show (call-with-values
          (lambda () (char-set-diff+intersection! (char-set-copy char-set:hex-digit)
                                                  (char-set-copy char-set:letter)))
        (lambda (d i) (list (chars d) (chars i)))))

;; The standard sets within Latin-1 (graphic and printing within ASCII: the first departure).
(show (latin-1-chars char-set:lower-case))
(show (latin-1-chars char-set:upper-case))
(show (latin-1-chars char-set:title-case))
(show (latin-1-chars char-set:letter))
(show (latin-1-chars char-set:digit))
(show (latin-1-chars char-set:letter+digit))
(show (chars (char-set-intersection char-set:graphic char-set:ascii)))
(show (char-set-size (char-set-intersection char-set:printing char-set:ascii)))
(show (map char->integer (char-set->list (char-set-intersection char-set:whitespace latin-1))))
(show (char-set-size char-set:iso-control))
(show (latin-1-chars char-set:punctuation))
(show (latin-1-chars char-set:symbol))
(show (latin-1-chars char-set:hex-digit))
(show (map char->integer (char-set->list (char-set-intersection char-set:blank latin-1))))
(show (char-set-size char-set:ascii))
(show (char-set-size char-set:empty))
(show (char-set-contains? char-set:full #\x10000))
;; A few beyond Latin-1, in both Unicode versions.
(show (map (lambda (cs) (char-set-contains? cs #\λ))
           (list char-set:letter char-set:lower-case char-set:upper-case char-set:graphic)))
(show (map (lambda (c) (char-set-contains? char-set:digit c)) (list #\x0663 #\x0967 #\x2163)))
(show (map (lambda (c) (char-set-contains? char-set:whitespace c)) (list #\x2003 #\x3000 #\x200B)))
(show (map (lambda (c) (char-set-contains? char-set:title-case c)) (list #\x01C5 #\x1F88 #\x01C4)))
