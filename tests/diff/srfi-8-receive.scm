;; SRFI 8 against chibi-scheme's: receive with each of the three forms of formals, the document's
;; quicksort, a body of definitions and expressions, and the values of its last expression.
(import (scheme base) (scheme write) (srfi 8))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

(show (receive (a b c) (values 1 2 3) (list c b a)))
(show (receive () (values) 'none))
(show (receive (x) 42 x))
(show (receive all (values 1 2 3) all))
(show (receive all (values) all))
(show (receive (a . rest) (values 1 2 3) (list a rest)))
(show (receive (a b . rest) (values 1 2) (list a b rest)))
(show (receive (q r) (floor/ 17 5) (list q r)))
(show (receive (s r) (exact-integer-sqrt 17) (+ (* s s) r)))

(define (partition pred lis)
  (let loop ((lis lis) (in '()) (out '()))
    (cond ((null? lis) (values (reverse in) (reverse out)))
          ((pred (car lis)) (loop (cdr lis) (cons (car lis) in) out))
          (else (loop (cdr lis) in (cons (car lis) out))))))
(define (precedes pivot) (lambda (x) (< x pivot)))
(define (qsort lis)
  (if (null? lis)
      '()
      (let ((pivot (car lis)) (others (cdr lis)))
        (receive (fore aft) (partition (precedes pivot) others)
          (append (qsort fore) (cons pivot (qsort aft)))))))
(show (qsort '(3 1 4 1 5 9 2 6 5 3 5)))

(show (receive (x y) (values 1 2) (define z (+ x y)) (* z 2)))
(show (call-with-values (lambda () (receive (a b) (values 1 2) (values b a))) list))
(show (let loop ((i 0) (acc 0))
        (if (= i 1000)
            acc
            (receive (q r) (floor/ i 7) (loop (+ i 1) (+ acc q r))))))
