;; SRFI 129, what tests/diff/srfi-129-titlecase.scm can't compare with chibi-scheme (that file's
;; header gives the SRFI's text for each), and the rest of what the SRFI says beyond its own test:
;; every titlecase letter, and errors.
(import (scheme base) (scheme char) (chibi test) (srfi 129))

(test-begin "srfi-129-departures")

;; ß has no simple titlecase mapping: char-titlecase gives it back. Its full mapping is Ss.
(test #\x00DF (char-titlecase #\x00DF))
(test "Ss" (string-titlecase "\x00DF;"))

;; Final_Sigma: a capital sigma at the end of a word lowercases to ς, elsewhere to σ.
(test "Σας Σας" (string-titlecase "ΣΑΣ ΣΑΣ"))
(test "Ὀδυσσεύς" (string-titlecase "ὈΔΥΣΣΕΎΣ"))
(test "Σσσ" (string-titlecase "σσσ"))
(test "Ας." (string-titlecase "ΑΣ."))
(test "Ασα" (string-titlecase "ΑΣΑ"))

;; Category Lt, all of it in the BMP (31 letters in Unicode 3.0, as SRFI 14 lists them).
(test 31 (let loop ((cp 0) (n 0))
           (cond ((= cp #x10000) n)
                 ((= cp #xD800) (loop #xE000 n))
                 (else (loop (+ cp 1) (if (char-title-case? (integer->char cp)) (+ n 1) n))))))

;; The titlecase of a titlecase letter is itself; of a letter with none, its uppercase.
(test #\x01C8 (char-titlecase #\x01C8))
(test #\x10400 (char-titlecase #\x10428))
(test #\x0031 (char-titlecase #\x0031))

;; A string already in titlecase.
(test "Abc Def" (string-titlecase "Abc Def"))

;; Errors: arguments of the wrong type.
(test-error (char-title-case? "a"))
(test-error (char-titlecase 97))
(test-error (string-titlecase #\a))

(test-end "srfi-129-departures")
