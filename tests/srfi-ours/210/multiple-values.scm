;; SRFI 210, what its repository's test (tests/srfi/210/srfi/210/test.sld) leaves out: each form
;; and procedure with zero values, one and several, and with no operands or transducers; each
;; operand evaluated once, and the procedure called with the values in order; set!-values with
;; each shape of formals, and its errors (too many values and too few, as a lambda's formals);
;; case-receive's clause selection, and no clause that matches; the errors the SRFI names (an
;; index past the values, a transducer that isn't a procedure); hygiene, a program's own list,
;; apply and values not changing the forms; and a continuation captured in a producer and resumed.
(import (scheme base) (scheme eval) (chibi test) (srfi 195) (srfi 210))

(test-begin "srfi-210-multiple-values")

(define (expand form) (eval form (environment '(scheme base) '(srfi 210))))

;; The document's examples.
(test "abc" (apply/mv string #\a (values #\b #\c)))
(test "abcd" (call/mv string (values #\a #\b) (values #\c #\d)))
(test '(a b c) (list/mv 'a (values 'b 'c)))
(test #(a b c) (vector/mv 'a (values 'b 'c)))
(test '(a b c) (list/mv (unbox (box/mv 'a (values 'b 'c)))))
(test 'b (value/mv 1 'a (values 'b 'c)))
(test 3 (coarity (values 'a 'b 'c)))
(test '(a (b)) (let ((x #f) (y #f)) (set!-values (x . y) (values 'a 'b)) (list x y)))
(test 5 (with-values (values 4 5) (lambda (a b) b)))
(test '(a (b)) (case-receive (values 'a 'b) ((x) #f) ((x . y) (list x y))))
(test '(3 5 7) (list/mv (bind/mv (values 1 2 3)
                                 (map-values (lambda (x) (* 2 x)))
                                 (map-values (lambda (x) (+ 1 x))))))
(test '(a b c) (list/mv (list-values '(a b c))))
(test '(a b c) (list/mv (vector-values #(a b c))))
(test '(a b c) (list/mv (box-values (box 'a 'b 'c))))
(test 'b (value 1 'a 'b 'c))
(test '(1 2 3) (list/mv (identity 1 2 3)))
(test '(3 5 7) (let ((f (map-values (lambda (x) (* 2 x))))
                     (g (map-values (lambda (x) (+ x 1)))))
                 (list/mv ((compose-left f g) 1 2 3))))
(test '(4 6 8) (let ((f (map-values (lambda (x) (* 2 x))))
                     (g (map-values (lambda (x) (+ x 1)))))
                 (list/mv ((compose-right f g) 1 2 3))))
(test '(#t #f #t) (list/mv ((map-values odd?) 1 2 3)))
(test '(3 6 9) (list/mv (bind/list '(1 2 3) (map-values (lambda (x) (* 3 x))))))
(test '(3 6 9) (list/mv (bind/box (box 1 2 3) (map-values (lambda (x) (* 3 x))))))
(test '(3 2) (list/mv (bind 1 (lambda (x) (values (* 3 x) (+ 1 x))))))

;; Zero values, one, and no operands.
(test '() (list/mv (values)))
(test '(1) (list/mv 1))
(test '(1 2) (list/mv 1 2 (values)))
(test #() (vector/mv (values)))
(test #(1 2 3) (vector/mv 1 2 3))
(test 0 (box-arity (box/mv (values))))
(test 1 (box-arity (box/mv 'a)))
(test 'a (unbox (box/mv 'a)))
(test 2 (box-arity (box/mv 'a (values 'b))))
(test 0 (coarity (values)))
(test 1 (coarity 'a))
(test 'a (value/mv 0 (values 'a 'b)))
(test 'c (value/mv 2 'a 'b (values 'c)))
(test '() (apply/mv list (values)))
(test 'none (apply/mv (lambda () 'none) (values)))
(test '() (call/mv list))
(test '() (call/mv list (values) (values)))
(test '(1 2 3) (call/mv list (values 1) (values) (values 2 3)))
(test 'none (with-values (values) (lambda () 'none)))
(test '() (list/mv (list-values '())))
(test '() (list/mv (vector-values #())))
(test '() (list/mv (box-values (box/mv (values)))))
(test 'x (box-values (box 'x)))
(test '() (list/mv (identity)))
(test '() (list/mv ((map-values odd?))))

;; No transducers: the values themselves; compose-left and compose-right of none is identity.
(test '(1 2) (list/mv (bind/mv (values 1 2))))
(test '(1 2) (list/mv (bind/list '(1 2))))
(test '(1 2) (list/mv (bind/box (box 1 2))))
(test 7 (bind 7))
(test '(1 2) (list/mv ((compose-left) 1 2)))
(test '(1 2) (list/mv ((compose-right) 1 2)))
(test '(1 2) (list/mv ((compose-left values) 1 2)))

;; Order: the values in the order the operands give them; compose-left runs the first transducer
;; first, compose-right the last.
(define (add-tag tag) (lambda args (apply values tag args)))
(test '(b a 1) (list/mv ((compose-left (add-tag 'a) (add-tag 'b)) 1)))
(test '(a b 1) (list/mv ((compose-right (add-tag 'a) (add-tag 'b)) 1)))
(test '(c b a 1) (list/mv ((compose-left (add-tag 'a) (add-tag 'b) (add-tag 'c)) 1)))
(test '(a b c 1) (list/mv ((compose-right (add-tag 'a) (add-tag 'b) (add-tag 'c)) 1)))
(test '(b a 1) (list/mv (bind 1 (add-tag 'a) (add-tag 'b))))
(test '(c b a 1 2) (list/mv (bind/list '(1 2) (add-tag 'a) (add-tag 'b) (add-tag 'c))))

;; Each operand, the operator and the producer evaluated once.
(define (list-sort-symbols syms)
  ;; The evaluation order is unspecified: compare the set of what ran, each once.
  (let loop ((order '(op a b p)) (out '()))
    (cond ((null? order) (reverse out))
          ((= 1 (count-of (car order) syms)) (loop (cdr order) (cons (car order) out)))
          (else (loop (cdr order) out)))))
(define (count-of x lis)
  (let loop ((lis lis) (n 0))
    (cond ((null? lis) n) ((eq? x (car lis)) (loop (cdr lis) (+ n 1))) (else (loop (cdr lis) n)))))
(test '((1 2 3) (op a b p))
      (let* ((log '())
             (note (lambda (x v) (set! log (cons x log)) v))
             (r (apply/mv (note 'op list) (note 'a 1) (note 'b 2) (note 'p 3))))
        (list r (list-sort-symbols log))))
(test 2 (let ((n 0)) (call/mv (begin (set! n (+ n 1)) list) (begin (set! n (+ n 1)) (values))) n))

;; set!-values: each shape of formals, globals and locals, and its unspecified result unused.
(define g1 #f)
(define g2 #f)
(test '(1 2) (begin (set!-values (g1 g2) (values 1 2)) (list g1 g2)))
(test '(x) (let ((a #f)) (set!-values (a) 'x) (list a)))
(test 'kept (let ((a 'kept)) (set!-values () (values)) a))
(test '(1 2 3) (let ((all #f)) (set!-values all (values 1 2 3)) all))
(test '() (let ((all #f)) (set!-values all (values)) all))
(test '(1 2 (3 4)) (let ((a #f) (b #f) (c #f)) (set!-values (a b . c) (values 1 2 3 4)) (list a b c)))
(test '(1 ()) (let ((a #f) (c #f)) (set!-values (a . c) 1) (list a c)))
;; The errors: too many values or too few for the formals, as for a lambda's.
(test-error (let ((a #f) (b #f)) (set!-values (a b) (values 1 2 3)) (list a b)))
(test-error (let ((a #f) (b #f)) (set!-values (a b) (values 1)) (list a b)))
(test-error (let ((a #f)) (set!-values (a . b) (values)) a))
(test-error (set!-values () (values 1)))
(test-error (expand '(let ((a 1)) (set!-values (a 1) (values 1 2)))))

;; case-receive: the first clause that matches the values; none is an error.
(test 'two (case-receive (values 1 2) ((a) 'one) ((a b) 'two) ((a . b) 'more)))
(test 'none (case-receive (values) ((a) 'one) (() 'none)))
(test '(1 (2 3)) (case-receive (values 1 2 3) ((a b) 'two) ((a . r) (list a r))))
(test '(1 2 3) (case-receive (values 1 2 3) (all all)))
(test 3 (case-receive 1 ((a) (define b 2) (+ a b))))
(test-error (case-receive (values 1 2 3) ((a) 'one) ((a b) 'two)))

;; The errors the SRFI names: an index that is no element; a transducer that isn't a procedure.
(test-error (value 3 'a 'b 'c))
(test-error (value -1 'a))
(test-error (value 1.0 'a 'b))
(test-error (value/mv 2 'a (values 'b)))
(test-error (bind/list '(1 2) 'not-a-procedure))
(test-error (bind 1 values 'not-a-procedure))
(test-error ((compose-left values 'not-a-procedure) 1))
(test-error ((map-values 'not-a-procedure) 1))
(test-error (bind/box 'not-a-box values))
(test-error (box-values 'not-a-box))
(test-error (list-values 'not-a-list))
(test-error (vector-values '(not a vector)))
(test-error (with-values (values 1 2) (lambda (a) a)))

;; Hygiene: the forms use (scheme base)'s apply, list, vector and let-values, and (srfi 195)'s
;; box, whatever a program binds those names to.
(test '(1 2 3)
      (let ((list vector) (apply #f) (values #f) (let-values #f))
        (list/mv 1 (identity 2 3))))
(test #(1 2) (let ((vector list) (apply #f)) (vector/mv 1 (identity 2))))
(test 2 (let ((box list) (apply #f)) (box-arity (box/mv 1 (identity 2)))))
(test 2 (let ((length #f) (apply #f)) (coarity (identity 'a 'b))))

;; A continuation captured in a producer, resumed with other values: the forms run again from
;; there, once with each.
(test '((a 1 2) (a 3) (a))
      (let ((k #f) (results '()))
        (let ((r (list/mv 'a (call/cc (lambda (c) (set! k c) (values 1 2))))))
          (set! results (cons r results))
          (cond ((= (length results) 1) (k 3))
                ((= (length results) 2) (k))
                (else (reverse results))))))
(test '(2 1 0)
      (let ((k #f) (results '()))
        (let ((n (coarity (call/cc (lambda (c) (set! k c) (values 'x 'y))))))
          (set! results (cons n results))
          (case (length results)
            ((1) (k 'z))
            ((2) (k))
            (else (reverse results))))))
(test '((10 20) (30 40))
      (let ((k #f) (results '()))
        (let ((r (with-values (call/cc (lambda (c) (set! k c) (values 10 20))) list)))
          (set! results (cons r results))
          (if (= (length results) 1) (k 30 40) (reverse results)))))

(test-end)
