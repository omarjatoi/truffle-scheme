;; SRFI 145 against chibi-scheme's: assume with true assumptions, which evaluates to obj's value,
;; with and without messages, and the document's f and foo on valid arguments. A false assumption
;; is left out: "It is an error if obj evaluates to a false value", and chibi, unless built with
;; the feature assumptions or debug, elides the check and returns obj, where assume is always
;; checked here and raises an error (src/srfi/scheme/srfi/145/assume.scm), which
;; tests/srfi-ours/145/assume.scm checks.
(import (scheme base) (scheme write) (srfi 145))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

(show (assume (+ 1 2)))
(show (assume 'x "a message" 1 2))
(show (assume #t))
(show (assume '()))
(show (assume (memv 3 '(1 2 3 4)) "3 is there"))

(define (g x) (+ x 1))
(define (f x)
  (assume (exact-integer? x) "f takes integer arguments" x)
  (g (* x x)))
(show (f 3))
(show (map f '(-2 0 5)))

(define (foo x a b)
  (case x
    ((plus) (+ a b))
    ((minus) (- a b))
    (else (assume #f "valid operators are plus/minus" x))))
(show (foo 'plus 3 5))
(show (foo 'minus 3 5))
