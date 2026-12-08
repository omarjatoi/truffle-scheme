;; SRFI 130 against chibi-scheme's: every procedure it exports, on strings within and beyond
;; Latin-1, its optional arguments included. A cursor is an index here, which SRFI 130 permits,
;; and an object of its own in chibi, so every cursor is printed as its index
;; (string-cursor->index), and cursors are made from indexes (string-index->cursor) where a
;; procedure takes one. What SRFI 130 leaves to the implementation is left out: whether an index
;; is a cursor (string-cursor? of an integer), and the errors.
;;
;; Three departures of chibi's are left out, which tests/srfi-ours/130/api.scm checks of ours:
;; - its string-every gives #t, where SRFI 130's gives "the one produced by the final application
;;   of the predicate";
;; - its string->vector/cursors ignores its start and end, where SRFI 130's is
;;   "string->vector/cursors s [start end]";
;; - its string-join's delimiter defaults to "", where SRFI 130's "defaults to a single space".
(import (scheme base) (scheme char) (scheme write) (srfi 130))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

(define greek (string #\x3B1 #\x3B2 #\x3B3 #\x1F600 #\d))
(define abc "abcabc")
(define (ix s c) (string-cursor->index s c))
(define (cur s i) (string-index->cursor s i))
(define (maybe-ix s c) (and c (string-cursor->index s c)))

;; Cursor operations
(show (string-cursor? (string-cursor-start abc)))
(show (string-cursor? 'a))
(show (ix greek (string-cursor-start greek)))
(show (ix greek (string-cursor-end greek)))
(show (string-ref/cursor greek (cur greek 3)))
(show (ix greek (string-cursor-next greek (cur greek 2))))
(show (ix greek (string-cursor-prev greek (cur greek 4))))
(show (ix greek (string-cursor-forward greek (cur greek 1) 3)))
(show (ix greek (string-cursor-back greek (cur greek 5) 2)))
(show (list (string-cursor=? (cur abc 1) (cur abc 1)) (string-cursor<? (cur abc 1) (cur abc 2))
            (string-cursor>? (cur abc 1) (cur abc 2)) (string-cursor<=? (cur abc 2) (cur abc 2))
            (string-cursor>=? (cur abc 1) (cur abc 2))))
(show (string-cursor-diff greek (cur greek 1) (cur greek 4)))
(show (string-cursor-diff abc 1 4))

;; Predicates
(show (string-null? ""))
(show (string-null? abc))
(show (string-every char-alphabetic? abc))
(show (string-every char-alphabetic? greek))
(show (string-every char-alphabetic? greek 0 3))
(show (string-any char-numeric? abc))
(show (string-any (lambda (c) (and (char=? c #\x3B2) 'beta)) greek))

;; Constructors
(show (string-tabulate (lambda (i) (integer->char (+ i #x3B1))) 4))
(show (string-unfold null? car cdr (string->list "hello") "hi " (lambda (x) " ho")))
(show (string-unfold-right null? car cdr (string->list "hello") " hi" (lambda (x) "ho ")))

;; Conversion
(show (string->list/cursors greek))
(show (string->list/cursors greek (cur greek 1) (cur greek 3)))
(show (string->vector/cursors greek))
(show (reverse-list->string '(#\a #\b #\x3B3)))
(show (string-join '("foo" "bar" "baz") " "))
(show (string-join '("foo" "bar" "baz") ":" 'suffix))
(show (string-join '("foo" "bar" "baz") ":" 'prefix))
(show (string-join '("") ":" 'suffix))
(show (string-join '("a") ":" 'strict-infix))

;; Selection
(show (substring/cursors greek (cur greek 1) (cur greek 4)))
(show (string-copy/cursors greek (cur greek 2)))
(show (string-copy/cursors abc 1 3))
(show (string-take greek 2))
(show (string-drop greek 2))
(show (string-take-right greek 2))
(show (string-drop-right greek 2))
(show (string-pad "325" 5))
(show (string-pad "8871325" 5))
(show (string-pad greek 7 #\*))
(show (string-pad-right greek 7 #\* 1 3))
(show (string-trim "  x  "))
(show (string-trim-right "  x  "))
(show (string-trim-both "  x  "))
(show (string-trim-both "12x34" char-numeric?))
(show (string-trim-both " a b " char-whitespace? 1 4))

;; Prefixes and suffixes
(show (string-prefix-length "abcd" "abxy"))
(show (string-suffix-length greek (string #\x3B3 #\x1F600 #\d)))
(show (string-prefix-length "xbcd" "bc" 1))
(show (string-suffix-length "abcd" "cd" 0 3 0 1))
(show (string-prefix? "ab" abc))
(show (string-prefix? "abd" abc))
(show (string-suffix? "bc" abc))
(show (string-suffix? "bc" "abcx" 0 2 0 3))

;; Searching
(show (ix abc (string-index abc (lambda (c) (char=? c #\c)))))
(show (ix abc (string-index abc char-numeric?)))
(show (ix abc (string-index abc (lambda (c) (char=? c #\b)) 2)))
(show (ix abc (string-index abc (lambda (c) (char=? c #\b)) 2 4)))
(show (ix abc (string-index-right abc (lambda (c) (char=? c #\b)))))
(show (ix abc (string-index-right abc char-numeric?)))
(show (ix abc (string-index-right abc (lambda (c) (char=? c #\b)) 0 3)))
(show (ix abc (string-skip "  ab" char-whitespace?)))
(show (ix abc (string-skip "    " char-whitespace?)))
(show (ix abc (string-skip-right "ab  " char-whitespace?)))
(show (ix abc (string-skip-right "    " char-whitespace?)))
(show (ix greek (string-index greek (lambda (c) (char=? c #\x1F600)))))
(show (maybe-ix abc (string-contains abc "ca")))
(show (maybe-ix abc (string-contains abc "cb")))
(show (maybe-ix abc (string-contains abc "")))
(show (maybe-ix abc (string-contains abc "bc" 2)))
(show (maybe-ix abc (string-contains abc "xbcx" 0 6 1 3)))
(show (maybe-ix greek (string-contains greek (string #\x3B3 #\x1F600))))
(show (maybe-ix abc (string-contains-right abc "bc")))
(show (maybe-ix abc (string-contains-right abc "bc" 0 4)))
(show (maybe-ix abc (string-contains-right abc "x")))

;; The whole string
(show (string-reverse greek))
(show (string-reverse abc 1 4))
(show (string-concatenate (list greek "-" abc)))
(show (string-concatenate-reverse '(" must be" "Hello, I") " going.XXXX" 7))
(show (string-fold cons '() greek))
(show (string-fold cons '() abc 1 3))
(show (string-fold-right cons '() greek))
(show (let ((out '()))
        (string-for-each-cursor (lambda (c) (set! out (cons (ix greek c) out))) greek)
        out))
(show (string-replicate "abc" 0 7))
(show (string-replicate "abcdef" -2 4))
(show (string-replicate "abcdef" 0 4 3 5))
(show (string-count abc (lambda (c) (char=? c #\a))))
(show (string-count abc (lambda (c) (char=? c #\a)) 1 4))
(show (string-replace "The TCL programmer endured daily ridicule."
                      "another miserable perl drone" 4 7 8 22))
(show (string-split "a,b,,c" ","))
(show (string-split ",a,b," "," 'prefix))
(show (string-split ",a,b," "," 'suffix))
(show (string-split "a,b,c" "," 'infix 1))
(show (string-split "abc" ""))
(show (string-split "" ","))
(show (string-filter char-alphabetic? "a1b2"))
(show (string-remove char-alphabetic? "a1b2"))
(show (string-filter char-alphabetic? "a1b2" 1 3))
