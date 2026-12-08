;; SRFI 149's template extensions against chibi-scheme, whose syntax-rules is the SRFI's sample:
;; (scheme base)'s syntax-rules has them (design.md D3, "Template extensions"; D18), and (srfi
;; 149), which chibi doesn't have, re-exports it. A pattern variable followed by more ellipses
;; in a template than in its pattern is repeated for the innermost excess ones; consecutive
;; ellipses are nested subtemplates.
(import (scheme base) (scheme write))

(define (show x) (write x) (newline))

;; The SRFI's examples.
(show (let-syntax ((my-append (syntax-rules () ((my-append (a ...) ...) '(a ... ...)))))
        (my-append (1 2 3) (4 5 6))))
(show (let-syntax ((foo (syntax-rules () ((foo (a b ...) ...) '(((a b) ...) ...)))))
        (foo (bar 1 2) (baz 3 4))))

;; Innermost excess: x, at depth 1, follows the outer ellipsis with ys' groups and is repeated
;; by the inner one (R6RS implementations would repeat it for the outer one instead).
(define-syntax pair-up
  (syntax-rules ()
    ((_ (x ...) ((y ...) ...)) '(((x y) ...) ...))))
(show (pair-up (1 2) ((a b) (c d e))))

;; A variable without ellipses, repeated at two depths (R7RS already allows this one).
(define-syntax tag-all
  (syntax-rules ()
    ((_ t ((y ...) ...)) '((t y ...) ...))))
(show (tag-all k ((1 2) (3) ())))

;; Three ellipses in a row flatten three levels.
(define-syntax flatten3
  (syntax-rules ()
    ((_ ((a ...) ...) ...) '(a ... ... ...))))
(show (flatten3 ((1 2) (3)) (() (4 5))))

;; Flattening with an element after it, a dotted tail, and in a vector.
(define-syntax flatten-around
  (syntax-rules ()
    ((_ (a ...) ...) '#(start a ... ... end))))
(show (flatten-around (1 2) () (3)))
(define-syntax flatten-dotted
  (syntax-rules ()
    ((_ (a ...) ... . rest) '(a ... ... . rest))))
(show (flatten-dotted (1 2) (3) . 4))

;; Consecutive ellipses in code, not just in quoted data.
(define-syntax sum-all
  (syntax-rules ()
    ((_ (n ...) ...) (+ n ... ...))))
(show (sum-all (1 2) (3 4 5) ()))

;; An escaped ellipsis beside the extension, in a macro that defines a macro.
(define-syntax define-flattener
  (syntax-rules ()
    ((_ name) (define-syntax name
                (syntax-rules ()
                  ((_ (x (... ...)) (... ...)) '(x (... ...) (... ...))))))))
(define-flattener flat)
(show (flat (a b) (c) (d e f)))

;; A custom ellipsis with the extensions.
(define-syntax custom
  (syntax-rules ::: ()
    ((_ (k v :::) :::) '((k v :::) :::))))
(show (custom (a 1 2) (b 3)))

;; Not here: a variable with an excess ellipsis beside consecutive ones, ((k v) ... ...) for
;; (_ (k v ...) ...), which tests/srfi-ours/149 has: SRFI 149 repeats k for the inner ellipsis,
;; giving ((a 1) (a 2) (b 3)) for (a 1 2) (b 3), where chibi-scheme 0.12 gives
;; ((a b) (1 2) (a b) (3)), k replaced by all its elements.

;; The "lifted" rule of the SRFI's rationale: ((_ <pattern> ...) (<template> ...)) from
;; ((_ . <pattern>) <template>).
(define-syntax lifted-swap
  (syntax-rules ()
    ((_ (a b c ...) ...) '((b a c ...) ...))))
(show (lifted-swap (1 2) (3 4 5 6)))
