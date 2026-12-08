;; Tests of SRFI 111, Boxes (ours: its repository has none): every name (srfi 111) exports, with
;; what the SRFI's specification says of each, and what design.md D21 ("Boxes") decides where it
;; leaves a choice: equal? is eqv?, as for records ("implementation-dependent"), and no
;; autoboxing (its optional section), so unbox and set-box! of a value that is no box raise an
;; error. tests/diff/srfi-111-boxes.scm compares the rest with chibi-scheme.
(import (scheme base)
        (scheme write)
        (srfi 64)
        (srfi 111))

(test-begin "srfi-111-boxes")

;; (box value): "Returns a newly allocated box initialized to value."
(test-assert "box makes a box" (box? (box 1)))
(test-equal "initialized to value" 'a (unbox (box 'a)))
(test-assert "newly allocated" (not (eq? (box 1) (box 1))))
(test-assert "a box of a box" (box? (unbox (box (box 1)))))
(test-equal "a box of a box's value" 1 (unbox (unbox (box (box 1)))))

;; (box? object): "#t if object is a box, and #f otherwise", a type "disjoint from all other
;; Scheme types".
(test-equal "box? of other values" '(#f #f #f #f #f #f #f #f #f)
  (map box? (list 1 'a "a" #\a '() (list 1) (vector 1) (lambda () 1) (make-parameter 1))))
(test-equal "no other predicate holds of a box" '(#f #f #f #f #f #f #f #f #f)
  (let ((b (box 1)))
    (map (lambda (p) (p b))
         (list pair? vector? procedure? string? symbol? number? char? null? bytevector?))))

;; (unbox box): "Returns the current value of box."  (set-box! box value): "Changes box to hold
;; value."
(test-equal "set-box! changes the value" 2 (let ((b (box 1))) (set-box! b 2) (unbox b)))
(test-equal "shared: a change is seen through every reference" '(9 9)
  (let* ((b (box 0)) (l (list b b)))
    (set-box! (car l) 9)
    (list (unbox (car l)) (unbox (cadr l)))))
(test-equal "call by reference" 6
  (let ((b (box 1)))
    (define (add! r n) (set-box! r (+ (unbox r) n)))
    (add! b 2)
    (add! b 3)
    (unbox b)))

;; "two boxes are both eq? and eqv? iff they are the product of the same call to box": equal? on
;; two boxes is eqv? here, as records' (design.md D21, "Boxes").
(test-assert "eq? to itself" (let ((b (box 1))) (eq? b b)))
(test-assert "eqv? to itself" (let ((b (box 1))) (eqv? b b)))
(test-assert "not eqv? to another" (not (eqv? (box 1) (box 1))))
(test-assert "equal? to itself" (let ((b (box 1))) (equal? b b)))
(test-assert "equal? is eqv?" (not (equal? (box 1) (box 1))))
(test-assert "equal? lists of one box" (let ((b (box 1))) (equal? (list b) (list b))))

;; Printed without their contents (design.md D21, "Boxes").
(test-equal "written" "#<box>"
  (let ((port (open-output-string)))
    (write (box '(1 2)) port)
    (get-output-string port)))
(test-equal "a box that holds itself" "(#<box>)"
  (let ((b (box #f))
        (port (open-output-string)))
    (set-box! b (list b))
    (write (unbox b) port)
    (get-output-string port)))

;; No autoboxing: errors.
(define-syntax raises?
  (syntax-rules ()
    ((_ e) (guard (x ((error-object? x) #t)) e #f))))
(test-assert "unbox of a non-box" (raises? (unbox 1)))
(test-assert "set-box! of a non-box" (raises? (set-box! (list 1) 2)))

;; A continuation resumed after a set-box! sees the box as it is: a box is a heap object.
(test-equal "continuations share the box" '(1 2 3)
  (let ((b (box 0))
        (k #f)
        (seen '()))
    (call/cc (lambda (c) (set! k c)))
    (set-box! b (+ (unbox b) 1))
    (set! seen (cons (unbox b) seen))
    (if (< (unbox b) 3) (k #f))
    (reverse seen)))

;; A million boxes nested, made and walked in constant stack.
(test-equal "deeply nested boxes" 1000000
  (let loop ((i 0) (b (box 'end)))
    (if (< i 1000000)
        (loop (+ i 1) (box b))
        (let walk ((b b) (n 0))
          (if (box? (unbox b)) (walk (unbox b) (+ n 1)) n)))))

(test-end "srfi-111-boxes")
