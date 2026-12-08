;; SRFI 111, Boxes, against chibi-scheme's: each procedure on boxes of every kind of value, shared
;; boxes, boxes in structures, eq? and eqv?, and the errors of unbox and set-box! on a value that
;; is no box (neither autoboxes, SRFI 111's optional section).
;;
;; Not compared: what SRFI 111 leaves to the implementation, where the two differ (design.md D21,
;; "Boxes"), which tests/srfi-ours/111/boxes.scm checks of ours:
;; - equal? on two boxes that aren't eqv?, "implementation-dependent": chibi's boxes are records,
;;   which its equal? compares field by field, ours are equal? only when eqv?, as R7RS's equal?
;;   compares records here;
;; - how a box is written: chibi writes its record, {Box #43 1}, ours #<box>;
;; - boxes of other than one value, SRFI 195's, which chibi's (srfi 111) doesn't make.
(import (scheme base) (scheme write) (srfi 111))

(define (show label value)
  (write label)
  (display " => ")
  (write value)
  (newline))

(define-syntax error-of
  (syntax-rules ()
    ((_ e) (guard (x ((error-object? x) 'error) (else 'raised)) e 'no-error))))

(define values-of-every-kind
  (list 1 -7/3 2.5 (expt 2 100) "string" #\x 'symbol '() '(1 2) (vector 1 2) (bytevector 1 2) #t #f
        (if #f #f) car))

(show "box? of boxes" (map (lambda (v) (box? (box v))) values-of-every-kind))
(show "box? of the values" (map box? values-of-every-kind))
(show "unbox" (map (lambda (v) (eq? v (unbox (box v)))) values-of-every-kind))
(show "set-box!"
      (map (lambda (v)
             (let ((b (box 'old)))
               (set-box! b v)
               (eq? v (unbox b))))
           values-of-every-kind))

(define b (box 0))
(define l (list b b (vector b)))
(set-box! (car l) 'changed)
(show "shared" (list (unbox (cadr l)) (unbox (vector-ref (list-ref l 2) 0))))

(define (counter)
  (let ((count (box 0)))
    (lambda ()
      (set-box! count (+ 1 (unbox count)))
      (unbox count))))
(define c (counter))
(c)
(c)
(show "a box in a closure" (c))

(show "nested" (unbox (unbox (unbox (box (box (box 'inner)))))))
(show "eq?" (list (eq? b b) (eq? (box 1) (box 1)) (eqv? b b) (eqv? (box 1) (box 1))))
(show "equal? to itself" (list (equal? b b) (equal? (list b) (list b))))
(show "in an association list" (unbox (cdr (assq 'k (list (cons 'j (box 1)) (cons 'k (box 2)))))))
(show "memq" (length (memq b (list (box 1) b (box 2)))))

(define (swap! x y)
  (let ((t (unbox x)))
    (set-box! x (unbox y))
    (set-box! y t)))
(define x (box 'x))
(define y (box 'y))
(swap! x y)
(show "call by reference" (list (unbox x) (unbox y)))

(show "unbox of a non-box" (error-of (unbox 1)))
(show "unbox of a pair" (error-of (unbox (cons 1 2))))
(show "set-box! of a non-box" (error-of (set-box! (vector 1) 2)))
