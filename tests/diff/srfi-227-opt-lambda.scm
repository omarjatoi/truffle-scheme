;; SRFI 227 against chibi-scheme's: opt-lambda and opt*-lambda with required, optional and rest
;; variables, the document's examples, let-optionals and let-optionals*, and (srfi 227
;; definition)'s define-optionals and define-optionals*. One departure of chibi's is left out,
;; which tests/srfi-ours/227/examples.scm checks of ours: a procedure without a rest variable
;; called with more than n + m arguments, which "is an assertion violation" (the SRFI), is an error
;; here, where chibi ignores the extra arguments (its (chibi optional): "otherwise any extra values
;; are unused").
(import (scheme base) (scheme write) (srfi 227) (srfi 227 definition))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; The document's examples.
(define f
  (opt-lambda (a b (c 1) (d 2) . r)
    (list a b c d r)))
(show (f 1 2))
(show (f 1 2 3))
(show (f 1 2 3 4))
(show (f 1 2 3 4 5))

(define n 1)
(define g
  (opt-lambda (n (m (* n 2)))
    (list n m)))
(show (g 2))
(show (g 2 3))
(set! n 2)
(show (g 1))
(show (g 1 2))

(define g*
  (opt*-lambda (n (m (* n 2)))
    (list n m)))
(set! n 1)
(show (g* 2))
(show (g* 2 3))

(show (let-optionals '(1 2) (x . y) (list x y)))
(show (let-optionals '(1) (x (y 2) (z 3)) (list x y z)))
(show (let-optionals* '(1 3) (x (y 2) (z (+ x y))) (list x y z)))

(define-optionals (f1 x (y 1))
  (list x y))
(show (f1 0))
(show (f1 0 5))
(define-optionals* (f2 x (y (* x x)) . z)
  (list x y z))
(show (f2 3))
(show (f2 3 4 5 6))

;; Only optional variables; a rest variable alone.
(show ((opt-lambda ((x 'a) (y 'b)) (list x y))))
(show ((opt-lambda ((x 'a) (y 'b)) (list x y)) 1))
(show ((opt-lambda ((x 'a) . r) (list x r)) 1 2 3))
(show ((opt-lambda r r) 1 2))
(show ((opt*-lambda (a (b (* a 2)) (c (* b 2))) (list a b c)) 1))
(show ((opt*-lambda (a (b (* a 2)) (c (* b 2))) (list a b c)) 1 5))

;; An init runs only when its argument is missing.
(define count 0)
(define h (opt-lambda (x (y (begin (set! count (+ count 1)) 0))) (list x y)))
(show (let* ((r (h 5 6))) (list r count)))
(show (let* ((r (h 5))) (list r count)))

;; The body is a body.
(show ((opt-lambda (x (y 2)) (define z (* x y)) (+ z 1)) 3))
