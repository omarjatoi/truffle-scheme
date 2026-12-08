;; SRFI 98, An interface to access environment variables (plan.md M15-05):
;; get-environment-variable and get-environment-variables, which (srfi 98) exports, imported beside
;; (scheme base) and (scheme process-context), whose bindings it re-exports. The SRFI's examples
;; read a CGI program's variables and PATH, whose values depend on the environment: these check
;; what holds in any, that a variable that exists is a string and agrees with the list of all.
(import (scheme base) (scheme process-context) (srfi 98) (prefix (srfi os-environment-variables) s98:)
        (chibi test))

(test-begin "srfi-98")

(define all (get-environment-variables))

;; The list of all is an alist of strings.
(test #t (list? all))
(test #t (let loop ((all all))
           (or (null? all)
               (and (pair? (car all)) (string? (caar all)) (string? (cdar all))
                    (loop (cdr all))))))

;; Each variable of the list has its value; one that doesn't exist is #f.
(test #t (let loop ((all all))
           (or (null? all)
               (and (equal? (get-environment-variable (caar all)) (cdar all))
                    (loop (cdr all))))))
(test #f (get-environment-variable "SRFI_98_NO_SUCH_VARIABLE_EXISTS"))
(test #f (assoc "SRFI_98_NO_SUCH_VARIABLE_EXISTS" all))

(test #t (eq? get-environment-variable s98:get-environment-variable))
(test #t (eq? get-environment-variables s98:get-environment-variables))

(test-end)
