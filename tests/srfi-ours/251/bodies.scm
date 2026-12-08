;; Tests of SRFI 251, Mixing groups of definitions with expressions within bodies (ours): bodies are
;; D14's, one recursive scope over the whole body, which means what 251's nested scopes mean for
;; every body that keeps its visibility rule; a group that defines again what an earlier group
;; defined starts 251's nested scope (design.md D14, "Groups of definitions"). The SRFI document's
;; examples, its rationale's, and what its translation T gives.
(import (scheme base)
        (scheme write)
        (srfi 64)
        (srfi 251))

(test-begin "srfi-251-bodies")

(define (output thunk)
  (let ((port (open-output-string)))
    (parameterize ((current-output-port port))
      (thunk))
    (get-output-string port)))

;; The specification's examples. The first is "an error" in 251 (foo mentions the x a later group
;; defines): it keeps D14's meaning, the whole body's x.
(test-equal "an error in 251: D14's whole-body scope" "the result is: 42"
  (output (lambda ()
            (let ((x 0))
              (display "the result is")
              (define (foo) x)
              (display ": ")
              (define x 42)
              (display (foo))))))

(test-equal "the second example" "the result is: 42"
  (output (lambda ()
            (let ((x 0))
              (display "the result is")
              (define (foo) x)
              (define x 42)
              (display ": ")
              (display (foo))))))

(test-equal "the third example" "the result is: 0"
  (output (lambda ()
            (let ((x 0))
              (display "the result is")
              (define (foo) x)
              (display ": ")
              (define xx 42)
              (display (foo))))))

(test-equal "the fourth example, a definition a macro makes" "the result is: 0"
  (output (lambda ()
            (let ((x 0))
              (define-syntax define-thunk
                (syntax-rules ()
                  ((_ i v) (define (i) v))))
              (display "the result is")
              (display ": ")
              (define xx 42)
              (define-thunk foo x)
              (display (foo))))))

;; The rationale's: checks before the definitions, run first.
(define (double-square x)
  (unless (number? x)
    (error "double-square: not a number" x))
  (define y (square x))
  (* 2 y))

(test-equal "a check before a definition" 18 (double-square 3))
(test-error "the check runs before the definition's right-hand side" (double-square 'a))

(test-equal "expressions and groups run in order" '(1 2 3 4)
  (let ()
    (define log '())
    (define (note! x) (set! log (cons x log)))
    (note! 1)
    (define a (begin (note! 2) 'a))
    (note! 3)
    (define b (begin (note! 4) 'b))
    (reverse log)))

(test-equal "a group's procedures call each other" '(#t #f)
  (let ()
    (define n 4)
    (newline (open-output-string))
    (define (ev? k) (if (= k 0) #t (od? (- k 1))))
    (define (od? k) (if (= k 0) #f (ev? (- k 1))))
    (list (ev? n) (od? n))))

;; A group that defines again what an earlier group defined: 251's T nests its scope.
(test-equal "a definition again, after an expression" "hi 2"
  (output (lambda ()
            (let ()
              (define x 1)
              (display "hi ")
              (define x 2)
              (display x)))))

(test-equal "the earlier group keeps its binding" '(1 2 1)
  (let ()
    (define x 1)
    (define (get) x)
    (define before x)
    (newline (open-output-string))
    (define x 2)
    (list before x (get))))

(test-equal "the whole later group is nested" 2
  (let ()
    (define x 1)
    (newline (open-output-string))
    (define (g) (h))
    (define (h) x)
    (define x 2)
    (g)))

(test-equal "incremental test values, as the rationale's test-group" '(2 4)
  (let ()
    (define results '())
    (define v (+ 1 1))
    (set! results (cons v results))
    (define v (+ 2 2))
    (set! results (cons v results))
    (reverse results)))

(test-equal "a keyword defined again" '(1 2)
  (let ()
    (define-syntax m (syntax-rules () ((_) 1)))
    (define one (m))
    (newline (open-output-string))
    (define-syntax m (syntax-rules () ((_) 2)))
    (list one (m))))

(test-equal "define-values again" '(1 2 3)
  (let ()
    (define-values (a b) (values 1 0))
    (define first a)
    (newline (open-output-string))
    (define-values (a b) (values 2 3))
    (list first a b)))

(test-equal "nested in a nested group" '(1 2 3)
  (let ()
    (define acc '())
    (define x 1)
    (set! acc (cons x acc))
    (define x 2)
    (set! acc (cons x acc))
    (define x 3)
    (set! acc (cons x acc))
    (reverse acc)))

(test-end "srfi-251-bodies")
