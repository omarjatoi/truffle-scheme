;; SRFI 115, where chibi-scheme's (the sample implementation ours is ported from) departs from the
;; SRFI's text, and ours follows the text: what tests/diff/srfi-115-regexp.scm leaves out. Each
;; group quotes the SRFI.
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define (matches? re str) (regexp-matches? re str))
(define (search->list re str . o)
  (let ((m (apply regexp-search re str o))) (and m (regexp-match->list m))))

(test-begin "srfi-115-departures")

;; nonl: "Match any character other than #\return or #\newline." chibi's matches #\return.
(test #f (matches? 'nonl "\r"))
(test #f (matches? 'nonl "\n"))

;; control: "In a Unicode context this corresponds to the Other property (Cc, Cf, Co, Cs or Cn). In
;; an ASCII context this corresponds to: `(/ ,(integer->char 0) ,(integer-char 31))". chibi's is
;; 0-31 in a Unicode context, and 0-31 and 127 in an ASCII one.
(test #t (matches? 'control "\x7F;"))
(test #t (matches? 'control "\x200B;"))
(test #t (matches? 'control "\xE000;"))
(test #f (matches? '(w/ascii control) "\x7F;"))

;; any: "Equivalent to ascii in an ASCII context." (~ x): "is equivalent to (- any x), thus in an
;; ASCII context the complement is always ASCII." chibi's are every character.
(test #f (matches? '(w/ascii any) "é"))
(test #f (matches? '(w/ascii (~ "a")) "é"))
(test #f (matches? '(w/ascii nonl) "é"))

;; whitespace: "In an ASCII context this corresponds to space, tab, line feed, form feed, and
;; carriage return." chibi's has the line tabulation too.
(test #f (matches? '(w/ascii space) "\x0B;"))

;; w/nocase: "In a Unicode context character and string literals match with the default simple
;; Unicode case-insensitive matching"; "In an ASCII context only the 52 ASCII letters (/ "a-zA-Z")
;; match case-insensitively to each other." chibi's matches a character's upper and lower case
;; only, in either context.
(test #t (matches? '(w/nocase "k") "\x212A;"))
(test #t (matches? '(w/nocase "s") "\x017F;"))
(test #t (matches? '(w/nocase "σ") "ς"))
(test #t (matches? '(w/nocase "\x01C4;") "\x01C5;"))
(test #f (matches? '(w/ascii (w/nocase "é")) "É"))

;; regexp-match->list: "Returns a list of all submatches in regexp-match as string or false,
;; beginning with the entire match 0." chibi's has two #f for a submatch that didn't match.
(test '("ac" "a" #f "c") (search->list '(: ($ "a") (? ($ "b")) ($ "c")) "ac"))

;; bog, eog: "Matches at the beginning/end of a single extended grapheme cluster without consuming
;; any characters"; "These always succeed in an ASCII context." chibi's find no boundary before a
;; cluster of two characters or more, and test it in an ASCII context too.
(test '("e\x0301;" "x") (regexp-extract '(: bog grapheme eog) "e\x0301;x"))
(test '("x" "e\x0301;") (regexp-extract '(: bog grapheme eog) "xe\x0301;"))
(test '("e") (search->list '(w/ascii (: "e" eog)) "e\x0301;"))

;; grapheme: the erratum of 2020-08-21, "(= 2 ,char-set:regional-indicator)"; TR29's Hangul
;; syllable sequence "L* (V+ | LV V* | LVT) T*". chibi's takes any number of regional
;; indicators, and no LV syllable with what follows it. "In an ASCII context this is equivalent
;; to any."
(test '("\x1F1EF;\x1F1F5;" "\x1F1FA;\x1F1F8;") (regexp-extract 'grapheme "\x1F1EF;\x1F1F5;\x1F1FA;\x1F1F8;"))
(test '("\xAC00;\x11A8;") (regexp-extract 'grapheme "\xAC00;\x11A8;"))
(test '("e") (regexp-extract '(w/ascii grapheme) "e\x0301;"))

(test-end "srfi-115-departures")
