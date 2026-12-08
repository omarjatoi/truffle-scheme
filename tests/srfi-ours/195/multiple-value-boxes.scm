;; Tests of SRFI 195, Multiple-value boxes (ours: its repository has none, and chibi-scheme has no
;; (srfi 195)): every name (srfi 195) exports, with the SRFI document's example and what its
;; specification says of each, and the errors design.md D21 ("Boxes") raises where it says "it is
;; an error": set-box! with a number of values other than the box's, and an index that is not an
;; exact integer below it.
(import (scheme base)
        (scheme write)
        (srfi 1)
        (srfi 8)
        (srfi 64)
        (prefix (srfi 111) srfi-111:)
        (srfi 195))

(test-begin "srfi-195-multiple-value-boxes")

(define-syntax values->list
  (syntax-rules ()
    ((_ e) (call-with-values (lambda () e) list))))

(define-syntax raises?
  (syntax-rules ()
    ((_ e) (guard (x ((error-object? x) #t)) e #f))))

;; "In a Scheme system supporting both SRFI 111 and this SRFI, the bindings that are exported by
;; both SRFIs have to be the same."
(test-equal "(srfi 111)'s bindings" '(#t #t #t #t)
  (list (eq? box srfi-111:box) (eq? box? srfi-111:box?) (eq? unbox srfi-111:unbox)
        (eq? set-box! srfi-111:set-box!)))

;; (box value ...): "a newly allocated box initialized to the values".
(test-equal "a box of several values" '(1 2 3) (values->list (unbox (box 1 2 3))))
(test-equal "a box of no value" '() (values->list (unbox (box))))
(test-equal "a box of one value" '(a) (values->list (unbox (box 'a))))
(test-assert "each a box" (and (box? (box)) (box? (box 1)) (box? (box 1 2))))
(test-assert "newly allocated, even of no value" (not (eq? (box) (box))))

;; (box-arity box): "the number of values in box".
(test-equal "box-arity" '(0 1 2 5) (map box-arity (list (box) (box 1) (box 1 2) (box 1 2 3 4 5))))

;; (unbox-value box i): "the ith value of box".
(test-equal "unbox-value" '(a b c) (let ((b (box 'a 'b 'c))) (map (lambda (i) (unbox-value b i)) '(0 1 2))))
(test-equal "unbox-value of a box of one value" 'a (unbox-value (box 'a) 0))

;; (set-box! box value ...): "Changes box to hold values."
(test-equal "set-box! of several values" '(x y z)
  (let ((b (box 1 2 3))) (set-box! b 'x 'y 'z) (values->list (unbox b))))
(test-equal "set-box! of no value" '() (let ((b (box))) (set-box! b) (values->list (unbox b))))
(test-equal "set-box! of one value" '(2) (let ((b (box 1))) (set-box! b 2) (values->list (unbox b))))

;; (set-box-value! box i obj): "Changes the ith value of box to obj."
(test-equal "set-box-value!" '(1 x 3)
  (let ((b (box 1 2 3))) (set-box-value! b 1 'x) (values->list (unbox b))))
(test-equal "set-box-value! of a box of one value" 'x
  (let ((b (box 1))) (set-box-value! b 0 'x) (unbox b)))

;; The values unbox returns are not the box's: a later change doesn't change them, nor they the box.
(test-equal "unbox's values are a copy" '((1 2) (x 2))
  (let* ((b (box 1 2))
         (before (values->list (unbox b))))
    (set-box-value! b 0 'x)
    (list before (values->list (unbox b)))))

;; "It is an error if set-box! is called with a number of values that differs from the number of
;; values in the box being set": an error raised (design.md D21, "Boxes").
(test-assert "set-box! with fewer values" (raises? (set-box! (box 1 2) 1)))
(test-assert "set-box! with more values" (raises? (set-box! (box 1) 1 2)))
(test-assert "set-box! with values for a box of none" (raises? (set-box! (box) 1)))
(test-assert "the box unchanged after the error" (equal? '(1 2) (let ((b (box 1 2)))
                                                                 (raises? (set-box! b 3))
                                                                 (values->list (unbox b)))))

;; "It is an error if i is not an exact integer between 0 and n - 1."
(test-assert "unbox-value past the end" (raises? (unbox-value (box 1 2) 2)))
(test-assert "unbox-value of a negative index" (raises? (unbox-value (box 1 2) -1)))
(test-assert "unbox-value of an inexact index" (raises? (unbox-value (box 1 2) 1.0)))
(test-assert "unbox-value of a box of none" (raises? (unbox-value (box) 0)))
(test-assert "set-box-value! past the end" (raises? (set-box-value! (box 1) 1 'x)))
(test-assert "set-box-value! of a bignum index" (raises? (set-box-value! (box 1) (expt 2 70) 'x)))
(test-assert "box-arity of a non-box" (raises? (box-arity (vector 1 2))))
(test-assert "unbox-value of a non-box" (raises? (unbox-value (vector 1 2) 0)))

;; The SRFI's example: fold*, a fold whose seeds are a box's values.
(define (fold* kons* knil* clist . clist*)
  (unbox (apply fold
                (lambda args
                  (call-with-values (lambda () (apply kons* args)) box))
                knil*
                clist
                clist*)))

(test-equal "the SRFI's fold* example" '((5 4 3 2 1) 5)
  (values->list
   (fold* (lambda (e b)
            (receive (lis n) (unbox b)
              (values (cons e lis) (+ 1 n))))
          (box '() 0) '(1 2 3 4 5))))

;; A box of several values is still one value, and its arity never changes.
(test-equal "a box of several values in a list" '(2 3)
  (map box-arity (list (box 1 2) (box 1 2 3))))
(test-equal "set-box-value! keeps the arity" 3
  (let ((b (box 1 2 3))) (set-box-value! b 2 'x) (box-arity b)))

;; A continuation resumed after set-box! sees the box's current values.
(test-equal "continuations share the box" '((1 a) (2 a) (3 a))
  (let ((b (box 0 'a))
        (k #f)
        (seen '()))
    (call/cc (lambda (c) (set! k c)))
    (receive (n tag) (unbox b) (set-box! b (+ n 1) tag))
    (set! seen (cons (values->list (unbox b)) seen))
    (if (< (unbox-value b 0) 3) (k #f))
    (reverse seen)))

(test-end "srfi-195-multiple-value-boxes")
