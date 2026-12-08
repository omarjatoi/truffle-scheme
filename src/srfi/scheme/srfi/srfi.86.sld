;; SRFI 86, MU and NU simulating VALUES & CALL-WITH-VALUES, and their related LET-syntax (design.md
;; D21; docs/srfi.md): the SRFI document's implementation, 86/mu-and-nu.scm, unchanged. It exports
;; the four forms the document specifies; the rest of the file is their helpers. Of alet's and
;; alet*'s syntax-rules identifiers, and and values are (scheme base)'s, and opt, cat, key and rec
;; are unbound here, so a program's unbound opt matches the library's. A program that also imports
;; SRFI 31's rec, which binds rec, renames it, or alet's (rec ...) is no longer the literal.
(define-library (srfi 86)
  (import (scheme base))
  (export mu nu alet alet*)
  (include "86/mu-and-nu.scm"))
