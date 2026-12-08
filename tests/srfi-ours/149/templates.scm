;; Tests of SRFI 149, Basic syntax-rules template extensions (ours): (srfi 149)'s syntax-rules,
;; the same binding as (scheme base)'s (design.md D3, "Template extensions"), with the SRFI
;; document's examples and what its specification says: more ellipses after a pattern variable
;; in a template than in its pattern repeat it for the innermost excess ones, consecutive
;; ellipses are nested subtemplates, and a subtemplate followed by an ellipsis needs a pattern
;; variable its pattern follows by as many ("it is an error", a syntax error here, D18).
(import (scheme base)
        (scheme eval)
        (srfi 64)
        (srfi 149)
        (prefix (only (scheme base) syntax-rules) base:))

(test-begin "srfi-149-templates")

(test-equal "the abstract's first example" '(1 2 3 4 5 6)
  (let-syntax
      ((my-append
        (syntax-rules ()
          ((my-append (a ...) ...) '(a ... ...)))))
    (my-append (1 2 3) (4 5 6))))

(test-equal "the abstract's second example" '(((bar 1) (bar 2)) ((baz 3) (baz 4)))
  (let-syntax
      ((foo
        (syntax-rules ()
          ((foo (a b ...) ...) '(((a b) ...) ...)))))
    (foo (bar 1 2) (baz 3 4))))

(test-equal "the same syntax-rules as (scheme base)'s" '(1 2 3)
  (let-syntax ((m (base:syntax-rules () ((_ (a ...) ...) '(a ... ...)))))
    (m (1) (2 3))))

(define-syntax pair-up
  (syntax-rules ()
    ((_ (x ...) ((y ...) ...)) '(((x y) ...) ...))))

(test-equal "repeated for the innermost excess ellipses" '(((1 a) (1 b)) ((2 c) (2 d) (2 e)))
  (pair-up (1 2) ((a b) (c d e))))

(define-syntax replicate
  (syntax-rules ()
    ((_ x (y ...) ...) '((x y ...) ...))))

(test-equal "a variable without ellipses at any depth" '((k 1 2) (k) (k 3))
  (replicate k (1 2) () (3)))

(define-syntax deeper
  (syntax-rules ()
    ((_ (x ...) ((y ...) ...)) '(((x y) ...) ...))))

(test-equal "an excess ellipsis with no repetition" '()
  (deeper () ()))

(define-syntax flatten3
  (syntax-rules ()
    ((_ ((a ...) ...) ...) '(a ... ... ...))))

(test-equal "three consecutive ellipses" '(1 2 3 4 5)
  (flatten3 ((1 2) (3)) (() (4 5))))

(test-equal "consecutive ellipses as nested subtemplates" '((1 2 3) (1 2 3))
  (let-syntax ((nested (syntax-rules () ((_ (a ...) ...) '((a ...) ...))))
               (consecutive (syntax-rules () ((_ (a ...) ...) '(a ... ...)))))
    (list (apply append (nested (1) (2 3))) (consecutive (1) (2 3)))))

(define-syntax around
  (syntax-rules ()
    ((_ (a ...) ...) '#(start a ... ... end))))

(test-equal "in a vector, between other elements" #(start 1 2 3 end)
  (around (1 2) () (3)))

(define-syntax sum-all
  (syntax-rules ()
    ((_ (n ...) ...) (+ n ... ...))))

(test-equal "in code" 15 (sum-all (1 2) (3 4 5) ()))

(define-syntax custom
  (syntax-rules ::: ()
    ((_ (k v :::) :::) '((k v) ::: :::))))

(test-equal "with a custom ellipsis" '((a 1) (a 2) (b 3))
  (custom (a 1 2) (b 3)))

(define-syntax define-flattener
  (syntax-rules ()
    ((_ name)
     (define-syntax name
       (syntax-rules ()
         ((_ (x (... ...)) (... ...)) '(x (... ...) (... ...))))))))
(define-flattener flat)

(test-equal "escaped, in a macro's macro" '(a b c d e f) (flat (a b) (c) (d e f)))

(define-syntax lifted
  (syntax-rules ()
    ((_ (a b c ...) ...) '((b a c ...) ...))))

(test-equal "the rationale's lifted rule" '((2 1) (4 3 5 6)) (lifted (1 2) (3 4 5 6)))

(define (syntax-error? program)
  (guard (e (#t (error-object? e)))
    (eval program (environment '(scheme base) '(srfi 149)))
    #f))

(test-assert "a subtemplate with no variable of its depth is an error"
  (syntax-error?
   '(let-syntax ((m (syntax-rules () ((_ (a ...)) '((a ...) ...)))))
      (m (1 2)))))

(test-assert "a variable with fewer ellipses than its pattern's is an error"
  (syntax-error?
   '(let-syntax ((m (syntax-rules () ((_ (a ...) ...) '(a ...)))))
      (m (1 2)))))

(test-end "srfi-149-templates")
