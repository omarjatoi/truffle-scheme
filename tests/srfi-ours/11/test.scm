;; SRFI 11, Syntax for receiving multiple values (plan.md M15-05): let-values and let*-values,
;; which (srfi 11) exports, from the SRFI's examples, imported beside (scheme base), whose bindings
;; it re-exports.
(import (scheme base) (srfi 11) (srfi let-values) (chibi test))

(test-begin "srfi-11")

;; The SRFI's examples.
(test '(1 2 (3 4))
      (let-values (((a b . c) (values 1 2 3 4)))
        (list a b c)))

(test '(x y a b)
      (let ((a 'a) (b 'b) (x 'x) (y 'y))
        (let-values (((a b) (values x y))
                     ((x y) (values a b)))
          (list a b x y))))

(test '(x y x y)
      (let ((a 'a) (b 'b) (x 'x) (y 'y))
        (let*-values (((a b) (values x y))
                      ((x y) (values a b)))
          (list a b x y))))

;; A formals list that is one variable, no bindings, and a body with definitions.
(test '(1 2 3) (let-values ((all (values 1 2 3))) all))
(test 'empty (let-values () 'empty))
(test 7 (let*-values (((a) (values 3)) ((b) (values (+ a 1))))
          (define c (+ a b))
          c))
(test '() (let-values (((a . rest) (values 1))) rest))

(test-end)
