;; SRFI 145, assume (ours: the SRFI has no tests of its own; tests/diff/srfi-145-assume.scm
;; compares the true assumptions with chibi-scheme). "(assume obj message ...) ... evaluates to
;; the value of obj if obj evaluates to a true value. It is an error if obj evaluates to a false
;; value": here always checked, which the SRFI permits (src/srfi/scheme/srfi/145/assume.scm), an
;; error object with the messages, so the document's examples run, and a false assumption raises
;; an error a handler sees. (assume) is a syntax error.
(import (scheme base) (scheme eval) (chibi test) (srfi 145))

(test-begin "srfi-145")

;; A true assumption: obj's value, with or without messages.
(test 3 (assume (+ 1 2)))
(test 'x (assume 'x "a message" 1 2))
(test #t (assume #t))
(test '() (assume '()))

;; The document's f: assume, then the body.
(define (g x) (+ x 1))
(define (f x)
  (assume (exact-integer? x) "f takes integer arguments" x)
  (g (* x x)))
(test 10 (f 3))
(test-error (f 1.5))

;; The document's foo: an assumption that fails unconditionally.
(define (foo x a b)
  (case x
    ((plus) (+ a b))
    ((minus) (- a b))
    (else (assume #f "valid operators are plus/minus" x))))
(test 8 (foo 'plus 3 5))
(test -2 (foo 'minus 3 5))
(test-error (foo 'times 3 5))

;; The error: its message, the expression and the messages' values, which are evaluated.
(define (failure thunk)
  (guard (e ((error-object? e) (list (error-object-message e) (error-object-irritants e))))
    (thunk)
    'no-error))
(test '("invalid assumption" ((= 1 2) ())) (failure (lambda () (assume (= 1 2)))))
(test '("invalid assumption" ((> x 0) ("x is positive" -1)))
      (let ((x -1)) (failure (lambda () (assume (> x 0) "x is positive" x)))))
;; The messages are not evaluated when the assumption holds.
(test 1 (let ((evaluated #f))
          (assume 1 (begin (set! evaluated #t) "message"))
          (if evaluated 0 1)))

;; (assume) is a syntax error.
(test-error (eval '(assume) (environment '(scheme base) '(srfi 145))))

(test-end)
