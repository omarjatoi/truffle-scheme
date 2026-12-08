;; SRFI 227, what its repository's tests.sps (tests/srfi/227/) leaves out: the document's examples;
;; opt-formals of each shape (n and m zero or not, a rest variable or none); the inits evaluated
;; only for missing arguments, in the opt-lambda's environment (opt-lambda's) or with the
;; variables to their left (opt*-lambda's); the errors the SRFI names ("an assertion violation"
;; to pass more than n + m arguments, "a syntax violation if the same variable appears more than
;; once"); let-optionals over a computed list; define-optionals in a body; and a continuation
;; captured in an init and resumed.
(import (scheme base) (scheme eval) (chibi test) (srfi 227) (srfi 227 definition))

(test-begin "srfi-227-examples")

(define (expand form) (eval form (environment '(scheme base) '(srfi 227) '(srfi 227 definition))))

;; The document's examples.
(define f
  (opt-lambda (a b (c 1) (d 2) . r)
    (list a b c d r)))
(test '(1 2 1 2 ()) (f 1 2))
(test '(1 2 3 2 ()) (f 1 2 3))
(test '(1 2 3 4 ()) (f 1 2 3 4))
(test '(1 2 3 4 (5)) (f 1 2 3 4 5))

(define n 1)
(define g
  (opt-lambda (n (m (* n 2)))
    (list n m)))
(test '(2 2) (g 2))
(test '(2 3) (g 2 3))
(set! n 2)
(test '(1 4) (g 1))
(test '(1 2) (g 1 2))

(define g*
  (opt*-lambda (n (m (* n 2)))
    (list n m)))
(set! n 1)
(test '(2 4) (g* 2))
(test '(2 3) (g* 2 3))

(test '(1 (2)) (let-optionals '(1 2) (x . y) (list x y)))
(test '(1 2 3) (let-optionals '(1) (x (y 2) (z 3)) (list x y z)))
(test '(1 3 4) (let-optionals* '(1 3) (x (y 2) (z (+ x y))) (list x y z)))

(define-optionals (f1 x (y 1))
  (list x y))
(test '(0 1) (f1 0))
(define-optionals* (f2 x (y (* x x)) . z)
  (list x y z))
(test '(3 9 ()) (f2 3))

;; n and m zero, with and without a rest variable.
(test '() ((opt-lambda () '())))
(test '(1 2) ((opt-lambda r r) 1 2))
(test '(a) ((opt-lambda ((x 'a)) (list x))))
(test '(b) ((opt-lambda ((x 'a)) (list x)) 'b))
(test '(a ()) ((opt-lambda ((x 'a) . r) (list x r))))
(test '(1 (2 3)) ((opt-lambda ((x 'a) . r) (list x r)) 1 2 3))
(test '(1 2) ((opt-lambda (x y) (list x y)) 1 2))

;; An init runs only when its argument is missing, once.
(test '((5 6) 0)
      (let* ((count 0) (h (opt-lambda (x (y (begin (set! count (+ count 1)) 0))) (list x y))))
        (list (h 5 6) count)))
(test '((5 0) 1)
      (let* ((count 0) (h (opt-lambda (x (y (begin (set! count (+ count 1)) 0))) (list x y))))
        (let ((r (h 5))) (list r count))))
;; opt*-lambda's inits see the variables to their left, in order.
(test '(1 2 4 8) ((opt*-lambda (a (b (* a 2)) (c (* b 2)) (d (* c 2))) (list a b c d)) 1))
(test '(1 5 10 20) ((opt*-lambda (a (b (* a 2)) (c (* b 2)) (d (* c 2))) (list a b c d)) 1 5))
;; let-optionals over a list computed once.
(test '(3 (4 5))
      (let ((calls 0))
        (let-optionals (begin (set! calls (+ calls 1)) '(3 4 5)) (x . rest)
          (if (= calls 1) (list x rest) 'twice))))

;; The errors: too many arguments, and a variable twice.
(test-error (f1 1 2 3))
(test-error ((opt-lambda (a (b 1)) b) 1 2 3))
(test-error ((opt*-lambda (a (b 1)) b) 1 2 3))
(test-error (let-optionals '(1 2 3) (x (y 2)) y))
(test-error ((opt-lambda (a (b 1)) b)))
(test-error (expand '(opt-lambda (a (a 1)) a)))
(test-error (expand '(opt-lambda (a b a) a)))

;; define-optionals in a body.
(test 15 (let ()
           (define-optionals (sum x (y 5) . more) (apply + x y more))
           (+ (sum 1) (sum 1 2 3 3))))

;; A continuation captured in an init and resumed: the body runs again with the new value.
(test '((1 0) (1 10))
      (let ((k #f) (results '()))
        (let ((r ((opt-lambda (x (y (call/cc (lambda (c) (set! k c) 0)))) (list x y)) 1)))
          (set! results (cons r results))
          (if (= (length results) 1) (k 10))
          (reverse results))))

(test-end)
