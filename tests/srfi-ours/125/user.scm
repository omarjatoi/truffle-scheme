;; SRFI 125 on a table over the program's procedures or comparator (design.md D21, "Hash tables";
;; plan.md M15-22), each the same equivalence as a built-in one: (srfi 125) calls its type test,
;; hash function and equality from Scheme. built-in.scm runs the same over the built-in
;; equivalences, default-comparator.scm over SRFI 128's default comparator. user-2.scm has the
;; tables over the program's comparator and eq?.
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(include "battery.scm")

(test-begin "srfi-125-user")

(battery 'user-eqv (lambda () (make-hash-table (lambda (a b) (eqv? a b)) hash)) numbers same)
(battery 'user-string-ci (lambda () (make-hash-table (lambda (a b) (string-ci=? a b)) string-ci-hash)) strings upcase)
(test-end "srfi-125-user")
