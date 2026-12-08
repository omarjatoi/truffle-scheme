;; M15-05: SRFI 98's environment variables, re-exported from (scheme process-context), against
;; chibi's (srfi 98). The values depend on the environment, so this writes what holds in any.
(import (scheme base) (scheme write) (srfi 98))

(define all (get-environment-variables))

(define (every? ok? xs)
  (or (null? xs) (and (ok? (car xs)) (every? ok? (cdr xs)))))

(write (list (list? all)
             (every? (lambda (p) (and (pair? p) (string? (car p)) (string? (cdr p)))) all)
             (every? (lambda (p) (equal? (get-environment-variable (car p)) (cdr p))) all)
             (get-environment-variable "SRFI_98_NO_SUCH_VARIABLE_EXISTS")))
(newline)
