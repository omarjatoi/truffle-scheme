;; SRFI 129 against chibi-scheme's: its three procedures, on the SRFI document's examples, the
;; sample implementation's test cases and its table of titlecase mappings (titlemaps.scm), and
;; word breaks. Two departures of chibi's are left out, which tests/srfi-ours/129/departures.scm
;; checks of ours: its char-titlecase of #\ß is #\ẞ, where SRFI 129's gives "the titlecase
;; equivalent of char, if that character exists in the implementation, and char otherwise", and
;; Unicode's simple titlecase mapping of ß is none (UnicodeData.txt); and its string-titlecase
;; never gives a final sigma, where SRFI 129's "applies the Unicode full string lowercasing
;; algorithm", whose Final_Sigma maps Σ to ς at the end of a word (SpecialCasing.txt).
(import (scheme base) (scheme char) (scheme write) (srfi 129))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; Code points, so that the output is ASCII.
(define (codes s) (map char->integer (string->list s)))

(show (map char-title-case? (list #\x01C5 #\x01C8 #\x01CB #\x01F2 #\x1F88 #\x1FFC)))
(show (map char-title-case? (list #\a #\A #\x01C4 #\x01C6 #\x1F80 #\1 #\space)))
(show (map (lambda (c) (char->integer (char-titlecase c)))
           (list #\a #\z #\A #\1 #\x01C4 #\x01C5 #\x01C6 #\x01C7 #\x01C9 #\x01CA #\x01CC #\x01F1 #\x01F3
                 #\x1F80 #\x1F88 #\x1FB3 #\x1FC3 #\x1FF3 #\x00E0 #\x03B1 #\x0434 #\x00FF)))
(show (map char-upper-case? (list #\x01C4 #\x01C5 #\x01C6)))
(show (map char-lower-case? (list #\x01C4 #\x01C5 #\x01C6)))

;; The document's example, and its tests.
(show (string-titlecase "flOO powDER"))
(show (codes (string-titlecase "\xFB02;oo powDER")))
(show (codes (string-titlecase "\x01C5;")))
(show (codes (string-titlecase "\x01C4;")))
(show (string-titlecase "\x00DF;"))
(show (codes (string-titlecase "x\x0130;")))
(show (codes (string-titlecase "\x1F80;")))
(show (codes (string-titlecase "\x1F88;")))
(show (string-titlecase "bAr baZ"))
(show (string-titlecase "FLOO BAR"))
(show (codes (string-titlecase "Ba\xFB04;e")))
(show (codes (string-titlecase "\x01C7;ub\x01C7;ana")))
(show (codes (string-titlecase "\x01C8;ub\x01C9;ana")))
(show (codes (string-titlecase "\x01C9;ub\x01C9;ana")))

;; Each multiple-character titlecase mapping of the sample's titlemaps.scm, at a word's start.
(show (map (lambda (cp) (codes (string-titlecase (string (integer->char cp)))))
           '(#x00DF #xFB00 #xFB01 #xFB02 #xFB03 #xFB04 #xFB05 #xFB06 #x0587 #xFB13 #xFB14 #xFB15
             #xFB16 #xFB17 #x0149 #x0390 #x03B0 #x01F0 #x1E96 #x1E97 #x1E98 #x1E99 #x1E9A #x1F50
             #x1F52 #x1F54 #x1F56 #x1FB6 #x1FC6 #x1FD2 #x1FD3 #x1FD6 #x1FD7 #x1FE2 #x1FE3 #x1FE4
             #x1FE6 #x1FE7 #x1FF6 #x1FB2 #x1FB4 #x1FC2 #x1FC4 #x1FF2 #x1FF4 #x1FB7 #x1FC7 #x1FF7)))
;; And after a cased character: their lowercase mappings.
(show (map (lambda (cp) (codes (string-titlecase (string #\a (integer->char cp)))))
           '(#x00DF #xFB00 #x0149 #x1F88 #x1FBC #x0130 #x01C4 #x01C5)))

;; Word breaks: a character that is not cased starts a word, whatever it is.
(show (string-titlecase "hello world"))
(show (string-titlecase "  hello,world!again"))
(show (string-titlecase "o'neil mcdonald-smith"))
(show (string-titlecase "1st 2ND 3rd"))
(show (string-titlecase "x\x0300;y"))
(show (string-titlecase ""))
(show (string-titlecase "ÉCOLE élève"))
(show (codes (string-titlecase "ДОБРЫЙ день")))
