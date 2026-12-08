(import (scheme base) (scheme write) (srfi 227))

;; SRFI 227: a procedure opt-lambda or opt*-lambda makes calls itself with a missing argument's
;; init in tail position, and its body is in tail position; let-optionals applies one such
;; procedure to the list (rule 5). A quarter of a million iterations of each, every one through
;; an init, under a heap a frame kept per iteration would overflow.
(define through-opt-lambda
  (opt-lambda (n acc (step 1))
    (if (= n 0) acc (through-opt-lambda (- n 1) (+ acc step)))))

(define through-opt*-lambda
  (opt*-lambda (n acc (step 1) (next (- n step)))
    (if (= n 0) acc (through-opt*-lambda next (+ acc step)))))

(define (through-let-optionals n acc)
  (if (= n 0)
      acc
      (let-optionals (list (- n 1)) (m (a (+ acc 1)))
        (through-let-optionals m a))))

(define (through-let-optionals* n acc)
  (if (= n 0)
      acc
      (let-optionals* (list n) (m (next (- m 1)) (a (+ acc 1)))
        (through-let-optionals* next a))))

(display (+ (through-opt-lambda 250000 0) (through-opt*-lambda 250000 0)
            (through-let-optionals 250000 0) (through-let-optionals* 250000 0)))
(newline)
