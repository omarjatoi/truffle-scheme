;; SRFI 125 on a table over each built-in equivalence but the strings' (design.md D21, "Hash
;; tables"; plan.md M15-22), given as a procedure or as a comparator: what (srfi 125) hashes and
;; compares in Java. What is ours beyond SRFI 125's text is checked too: a table's order is the
;; order its keys were added in. built-in-strings.scm runs the same over string=? and
;; string-ci=?, user.scm and default-comparator.scm over the program's procedures, tables.scm the
;; rest: as one file, they took minutes compiled at once (srfi_compile_125).
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(include "battery.scm")

(test-begin "srfi-125-built-in")

(battery 'eq? (lambda () (make-hash-table eq?)) symbols same)
(battery 'eqv? (lambda () (make-hash-table eqv?)) numbers same)
(battery 'equal? (lambda () (make-hash-table equal?)) structures copy)

;; The same tables, from a comparator, or another procedure that means the same.
(light 'eq-comparator (lambda () (make-hash-table eq-comparator)) symbols same)
(light 'symbol=? (lambda () (make-hash-table symbol=?)) symbols same)
(light 'eqv-comparator (lambda () (make-hash-table eqv-comparator)) numbers same)
(light 'equal-comparator (lambda () (make-hash-table equal-comparator)) structures copy)

(test-end "srfi-125-built-in")
