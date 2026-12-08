;; SRFI 129, Titlecase procedures (design.md D21; docs/srfi.md): ours, over the JDK's Unicode
;; tables (design.md D9), not the sample implementation's tables of Unicode 8. The procedures are
;; the Java primitives of SrfiStrPrimitives.java: char-title-case? is category Lt; char-titlecase
;; the simple titlecase mapping; string-titlecase gives a character that starts the string or
;; follows one that is not cased its full titlecase mapping, and every other one its full
;; lowercase mapping, Final_Sigma's included, as the SRFI defines it.
(define-library (srfi 129)
  (import (only (r7rs %primitives)
                %srfi-129-char-title-case? %srfi-129-char-titlecase %srfi-129-string-titlecase))
  (export (rename %srfi-129-char-title-case? char-title-case?)
          (rename %srfi-129-char-titlecase char-titlecase)
          (rename %srfi-129-string-titlecase string-titlecase)))
