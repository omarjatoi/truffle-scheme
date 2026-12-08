;; SRFI 31, rec (ours: the SRFI has no tests of its own): the document's examples, the factorial
;; as (rec (F N) ...) and as (rec F (lambda ...)), the stream of ones, and its "Test" session's
;; tail-recursive factorial; a body with definitions; and that rec binds nothing outside.
(import (scheme base) (scheme lazy) (chibi test) (srfi 31))

(test-begin "srfi-31")

;; Problem 1, the proposal's form.
(test 3628800 ((rec (F N) (if (zero? N) 1 (* N (F (- N 1))))) 10))
(test 1 ((rec (F N) (if (zero? N) 1 (* N (F (- N 1))))) 0))
;; Solution 2's form, which also denotes the factorial.
(test 120 ((rec F (lambda (N) (if (zero? N) 1 (* N (F (- N 1)))))) 5))

;; Problem 2: the constant stream of ones.
(define S (rec S (cons 1 (delay S))))
(test 1 (car S))
(test 1 (car (force (cdr (force (cdr S))))))
(test #t (eq? S (force (cdr S))))

;; The document's "Test": a tail-recursive factorial.
(define F (rec (F N)
            ((rec (G K L)
               (if (zero? K) L
                   (G (- K 1) (* K L)))) N 1)))
(test #t (procedure? F))
(test 1 (F 0))
(test 3628800 (F 10))

;; The procedure form takes any formals, and its body is a body.
(test '(1 (2 3)) ((rec (f a . rest) (list a rest)) 1 2 3))
(test '(1 2) ((rec (f . all) all) 1 2))
(test 6 ((rec (f n)
           (define (helper k) (* 2 k))
           (helper n))
         3))

;; rec binds its name for its own expression only.
(test 'outer (let ((G 'outer)) ((rec (G n) n) 1) G))

;; A deep loop through a rec procedure in tail position.
(test 'done ((rec (loop n) (if (= n 0) 'done (loop (- n 1)))) 100000))

(test-end)
