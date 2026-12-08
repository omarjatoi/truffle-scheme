;; The rest of user.scm's tests (its header says what they are): SRFI 125 on a table over the
;; program's comparator and over the program's eq?, a program of its own as the two compiled at
;; once took more than a minute on the executors.
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(include "battery.scm")

(test-begin "srfi-125-user 2")

(battery 'user-string (lambda () (make-hash-table (make-comparator string? (lambda (a b) (string=? a b)) #f string-hash)))
         strings copy)

(light 'user-eq (lambda () (make-hash-table (lambda (a b) (eq? a b)) hash-by-identity)) symbols same)

(test-end "srfi-125-user 2")
