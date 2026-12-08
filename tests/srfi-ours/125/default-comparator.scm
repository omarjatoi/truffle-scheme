;; SRFI 125 on a table over SRFI 128's default comparator, and over a comparator of the
;; program's that means equal? (design.md D21, "Hash tables"; plan.md M15-22): (srfi 125) calls
;; their hash function and equality from Scheme, as user.scm's tables do.
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(include "battery.scm")

(test-begin "srfi-125-default-comparator")

(battery 'default-comparator (lambda () (make-hash-table (make-default-comparator))) structures copy)

(light 'user-equal (lambda () (make-hash-table (make-comparator #t (lambda (a b) (equal? a b)) #f default-hash)))
       structures copy)

(test-end "srfi-125-default-comparator")
