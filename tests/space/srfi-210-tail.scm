(import (scheme base) (scheme write) (srfi 195) (srfi 210))

;; SRFI 210: each form and procedure that tail-calls a procedure does it in tail position (rule 5):
;; apply/mv's and call/mv's call, with-values' consumer, case-receive's clause body, bind/mv's,
;; bind/list's, bind/box's and bind's last transducer (after another), and compose-left's and
;; compose-right's last transducer. 100,000 iterations of each, under a heap a frame kept per
;; iteration would overflow.
(define (step n acc) (values (- n 1) (+ acc 1)))

(define (through-apply/mv n acc)
  (if (= n 0) acc (apply/mv through-apply/mv (- n 1) (values (+ acc 1)))))

(define (through-call/mv n acc)
  (if (= n 0) acc (call/mv through-call/mv (values) (step n acc))))

(define (through-with-values n acc)
  (if (= n 0) acc (with-values (step n acc) through-with-values)))

(define (through-case-receive n acc)
  (if (= n 0)
      acc
      (case-receive (step n acc)
        ((m) m)
        ((m a) (through-case-receive m a)))))

(define (through-bind/mv n acc)
  (if (= n 0) acc (bind/mv (values n acc) step through-bind/mv)))

(define (through-bind/list n acc)
  (if (= n 0) acc (bind/list (list n acc) step through-bind/list)))

(define (through-bind/box n acc)
  (if (= n 0) acc (bind/box (box n acc) step through-bind/box)))

(define (through-bind n acc)
  (if (= n 0) acc (bind n (lambda (n) (step n acc)) through-bind)))

(define (through-compose-left n acc)
  (if (= n 0) acc ((compose-left step through-compose-left) n acc)))

(define (through-compose-right n acc)
  (if (= n 0) acc ((compose-right through-compose-right step) n acc)))

(display (+ (through-apply/mv 100000 0) (through-call/mv 100000 0)
            (through-with-values 100000 0) (through-case-receive 100000 0)
            (through-bind/mv 100000 0) (through-bind/list 100000 0) (through-bind/box 100000 0)
            (through-bind 100000 0) (through-compose-left 100000 0)
            (through-compose-right 100000 0)))
(newline)
