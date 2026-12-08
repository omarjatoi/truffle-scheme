;; SRFI 23, Error reporting mechanism (plan.md M15-05): error, which (srfi 23) exports, imported
;; beside (scheme base), whose binding it re-exports. The SRFI has no examples; its error takes a
;; reason, a string, and any objects, and signals an error that reports them, which R7RS's error
;; does with an error object.
(import (scheme base) (srfi 23) (prefix (srfi error) s23:) (chibi test))

(test-begin "srfi-23")

(define (caught thunk)
  (guard (e ((error-object? e) (cons (error-object-message e) (error-object-irritants e))))
    (thunk)
    'no-error))

(test '("something went wrong") (caught (lambda () (error "something went wrong"))))
(test '("bad thing" 1 (two) "three")
      (caught (lambda () (error "bad thing" 1 '(two) "three"))))
;; error doesn't return: what follows it in a body never runs.
(test '("stop" 42) (caught (lambda () (error "stop" 42) (car '()))))
(test-error (error "an error"))

(test #t (eq? error s23:error))

(test-end)
