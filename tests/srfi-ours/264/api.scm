;; SRFI 264: what its repository's srfi-264-test.scm doesn't call (ssre->regexp, ssre-unbind,
;; errors), and every example of the SRFI's document.
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115) (srfi 264))

(test-begin "srfi-264-api")

;; The document's examples
(test '(: (? #\() ($ (= 3 numeric)) (** 0 3 (~ numeric)) ($ (= 3 numeric)) (** 0 3 (~ numeric)) ($ (= 4 numeric)))
      (ssre->sre "\\(?(\\d{3})\\D{0,3}(\\d{3})\\D{0,3}(\\d{4})"))
(test '(: (-> n #\A) (or (-> n (: #\f #\o #\o)) (-> n (: #\b #\a #\r))) (backref n))
      (ssre->sre "(?<n>A)(?:(?<n>foo)|(?<n>bar))\\k<n>"))
(test '(: bos (+ (~ (or #\$ #\| #\* #\+ #\? #\{ #\, #\} numeric #\-))))
      (ssre->sre "^[^$|*+?{,}\\d-]+"))
(test '(look-behind (look-ahead (: nonl (look-behind #\x)))) (ssre->sre "(?<=(?=.(?<=x)))"))
(test '(: #\a (* numeric)) (ssre->sre "a{d}*"))
(test '(: #\a (* (or numeric space))) (ssre->sre "a{d|s}*"))
(test '(: (* (~ space)) alpha) (ssre->sre "{~s}*{a}"))
(test '(** 1 2 (- punct #\.)) (ssre->sre "{p-[.]}{1,2}"))
(test '(+ (or (- punct #\.) alpha)) (ssre->sre "{{p-[.]}|a}+"))
(test '(+ (or (- punct #\.) alpha)) (ssre->sre "{p-[.]|a}+"))
(test '(: nonl nwb nonl) (ssre->sre ".{!b}."))
(test '(: nonl (or bow eow) (* nonl)) (ssre->sre ".{b}.*"))
(test '(: (or bos bow) nonl) (ssre->sre "{<s|<w}."))
(test '(: (or bos bow) nonl) (ssre->sre "{bos|bow}."))
(test '(? word) (ssre->sre "{<w>}?"))
(test '(>= 2 grapheme) (ssre->sre "{<g>}{2,}"))
(test '(w/nocase (: #\h #\e #\l #\l #\o)) (ssre->sre "(?i)hello"))
(test '(: (w/nocase #\h) #\e #\l #\l #\o) (ssre->sre "(?i:h)ello"))

;; ssre->regexp: a (srfi 115) regexp, the same one for the same string
(let ((re (ssre->regexp "(\\d+)-(\\d+)")))
  (test #t (regexp? re))
  (test #t (eq? re (ssre->regexp "(\\d+)-(\\d+)")))
  (test '("12-345" "12" "345") (regexp-match->list (regexp-search re "ab 12-345 cd"))))
(test #t (regexp-matches? (ssre->regexp "(?i)hello") "HeLLo"))
(test '("foo" "bar") (regexp-extract (ssre->regexp "\\w+") "foo, bar!"))
(test '("b") (regexp-match->list (regexp-search (ssre->regexp "(?<=a)b") "cbab")))
(test #t (regexp-matches? (ssre->regexp "^\\p{alpha}+$") "Ελληνική"))
(test "x-y" (regexp-replace-all (ssre->regexp "\\s+") "x \t y" "-"))

;; sre->ssre, and back
(test "a*b" (sre->ssre '(: (* #\a) #\b)))
(test '(: (* #\a) #\b) (ssre->sre (sre->ssre '(: (* #\a) #\b))))

;; ssre-definitions, ssre-bind and ssre-unbind
(let ((defs (ssre-definitions)))
  (let ((vowels (ssre-bind 'vowel 'cset '(or #\a #\e #\i #\o #\u) defs)))
    (parameterize ((ssre-definitions vowels))
      (test '(+ (or #\a #\e #\i #\o #\u)) (ssre->sre "\\p{vowel}+"))
      (test #t (regexp-matches? (ssre->regexp "\\p{vowel}+") "aeiou"))
      (test '(or #\a #\e #\i #\o #\u) (ssre->sre "{vowel}")))
    (parameterize ((ssre-definitions (ssre-unbind 'vowel vowels)))
      (test-error (ssre->sre "\\p{vowel}+")))
    (test #t (eq? defs (ssre-unbind 'no-such-name defs))))
  (test-error (ssre->sre "\\p{vowel}+")))
(parameterize ((ssre-definitions (ssre-bind 'Upper 'cset char-set:upper-case (ssre-definitions))))
  (test #t (regexp-matches? (ssre->regexp "\\p{Upper}+") "ÀΣЖ"))
  (test "{Upper}" (sre->ssre char-set:upper-case)))

;; Errors: an SSRE that isn't one, an SRE that isn't one
(test-error (ssre->sre "(ab"))
(test-error (ssre->regexp "[a"))
(test-error (sre->ssre '(frobnicate "x")))

(test-end "srfi-264-api")
