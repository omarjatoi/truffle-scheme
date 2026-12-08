;; SRFI 125 on a table over string=? and string-ci=? (design.md D21, "Hash tables"; plan.md
;; M15-22), given as a procedure or as a comparator: what (srfi 125) hashes and compares in Java,
;; as built-in.scm does over the other built-in equivalences.
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(include "battery.scm")

(test-begin "srfi-125-built-in-strings")

(battery 'string=? (lambda () (make-hash-table string=?)) strings copy)
(battery 'string-ci=? (lambda () (make-hash-table string-ci=?)) strings upcase)

(light 'string-comparator (lambda () (make-hash-table string-comparator)) strings copy)
(light 'string-ci-comparator (lambda () (make-hash-table string-ci-comparator)) strings upcase)

(test-end "srfi-125-built-in-strings")
