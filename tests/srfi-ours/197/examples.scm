;; SRFI 197, what its repository's test.scm (pipeline-operators.scm) leaves out: the document's
;; examples, with procedures for its letters; multiple values between steps, with and without
;; placeholders; the order chain evaluates its steps in, and nest's nesting, which may contain
;; syntax; the syntax errors the sample raises ("_ ... can only be used as a final argument", one
;; _ a step in chain-and, chain-when and nest); and a continuation captured in a step and resumed.
(import (scheme base) (scheme eval) (chibi test) (srfi 1) (srfi 197))

(test-begin "srfi-197-examples")

(define (expand form) (eval form (environment '(scheme base) '(srfi 197))))

;; The document's list pipeline.
(test 105 (chain '(1 2 3 4 5 6 7) (map (lambda (x) (+ x 1)) _) (filter odd? _) (fold * 1 _)))

;; (chain x (a b _)) is (a b x); (chain (a b) (c _ d) (e f _)) is (e f (c (a b) d)).
(test '(b x) (chain 'x (list 'b _)))
(test '(f (a b d)) (chain (list 'a 'b) (append _ '(d)) (list 'f _)))

;; Several values: (chain (a) (b _ _) (c _)), and the rest of them through _ ....
(define (two) (values 1 2))
(define (three) (values 1 2 3))
(test '(3) (chain (two) (+ _ _) (list _)))
(test '(1 c 2 3) (chain (three) (list _ 'c _ ...)))
(test '(c 1 2 3) (chain (three) (list 'c _ ...)))
(test '(1 c 2 3) (chain (three) - --- (list - 'c - ---)))
(test '(1 2 3) (call-with-values (lambda () (chain 0 (three))) list))
;; A step without a placeholder ignores its values, however many.
(test 'ignored (chain (three) (values 'ignored)))

;; Steps run left to right, each once.
(test '(a b c)
      (let ((order '()))
        (define (note x) (set! order (cons x order)) x)
        (chain (note 'a) (begin (note 'b) _) (begin (note 'c) _))
        (reverse order)))

;; describe-number, from the document's chain-when.
(define (describe-number n)
  (chain-when '()
    ((odd? n) (cons "odd" _))
    ((even? n) (cons "even" _))
    ((zero? n) (cons "zero" _))
    ((positive? n) (cons "positive" _))))
(test '("positive" "odd") (describe-number 3))
(test '("positive" "even") (describe-number 4))
(test '("zero" "even") (describe-number 0))
;; Every step skipped: the initial value.
(test 'initial (chain-when 'initial (#f (list _))))

;; chain-and stops at the first #f, and runs no step after it.
(test #f (let ((ran #f)) (chain-and 1 (and #f _) (begin (set! ran #t) _)) ran))
(test 4 (chain-and 1 (+ _ 1) (* _ 2)))

;; chain-lambda's arity is its first step's placeholders.
(test 7 ((chain-lambda (+ _ _) (+ 1 _)) 2 4))
(test-error ((chain-lambda (+ _ _) (+ 1 _)) 2))
(test 10 ((chain-lambda (+ _ ...) (* 2 _)) 1 1 1 2))
(test 0 ((chain-lambda (+ _ ...) (* 2 _))))

;; nest builds nested forms, special ones included; nest-reverse in the other order.
(test '(1 2 (3 (4) 5)) (nest '_ (1 2 _) (3 _ 5) (_) 4))
(test '(1 2 3 (4 5 6)) (nest (nest _2 '_2 (1 2 3 _2) _ 6) (_ 5 _2) 4))
(test 'yes (nest (if _ 'yes 'no) (let ((x 1)) _) (= x 1)))
(test '(a b (c d e)) (nest-reverse 'e (list 'c 'd _) (list 'a 'b _)))
(test 3 (nest 3))
(test 3 (nest-reverse 3))

;; The syntax errors.
(test-error (expand '(chain 1 (list _ ... _))))
(test-error (expand '(chain-lambda (list _ ... _))))
(test-error (expand '(chain-and 1 (list _ _))))
(test-error (expand '(chain-when 1 (#t (list _ _)))))
(test-error (expand '(nest (list 1) 2)))
(test-error (expand '(nest (list _ _) 2)))
(test-error (expand '(nest-reverse 2 (list 1))))

;; A continuation captured in a step, resumed: the steps after it run again.
(test '(2 20)
      (let ((k #f) (results '()))
        (chain (call/cc (lambda (c) (set! k c) 1))
               (* 2 _)
               ((lambda (x) (set! results (cons x results)) x) _))
        (if (= (length results) 1) (k 10))
        (reverse results)))

(test-end)
