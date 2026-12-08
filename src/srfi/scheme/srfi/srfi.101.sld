;; SRFI 101, Purely Functional Random-Access Pairs and Lists (design.md D21; docs/srfi.md): as the
;; sample's (srfi :101), the union of its two sublibraries, (srfi 101 procedures) and (srfi 101
;; syntax), David Van Horn's sample ported to R7RS (101/srfi-101.scm says what changed).
;;
;; Its pair?, cons, car, list, quote and the rest mean other things than R7RS's, so a program that
;; imports (srfi 101) with (scheme base) excludes or renames those of (scheme base), as the SRFI's
;; own test does; without that, the import is a syntax error that names one (R7RS section 5.2).
(define-library (srfi 101)
  (import (srfi 101 procedures) (srfi 101 syntax))
  (export quote pair? cons car cdr
          caar cadr cddr cdar
          caaar caadr caddr cadar cdaar cdadr cdddr cddar
          caaaar caaadr caaddr caadar cadaar cadadr cadddr caddar
          cdaaar cdaadr cdaddr cdadar cddaar cddadr cddddr cdddar
          null? list? list make-list length length<=? append reverse
          list-tail list-ref list-set list-ref/update map for-each
          random-access-list->linear-access-list linear-access-list->random-access-list))
