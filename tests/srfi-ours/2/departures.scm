;; SRFI 2, what tests/diff/srfi-2-and-let.scm can't compare with chibi-scheme, and chibi's
;; test.sld (tests/srfi/2/) leaves out: a claw that is none of the SRFI's three forms, "CLAW ::=
;; (VARIABLE EXPRESSION) | (EXPRESSION) | BOUND-VARIABLE", is a syntax error here, where chibi
;; takes it as an expression (its "Extension"; test.sld's commented-out test-syntax-error cases);
;; the SRFI's examples; a body as a body; variables that needn't be unique (the 2020-06-08
;; erratum); and a continuation resumed between claws.
(import (scheme base) (scheme char) (scheme eval) (chibi test) (srfi 2))

(test-begin "srfi-2-departures")

(define (expand form) (eval form (environment '(scheme base) '(srfi 2))))

;; A claw that is not a list must be a variable; nor may a binding claw bind a non-variable.
(test-error (expand '(and-let* (#f (x 1)))))
(test-error (expand '(and-let* (2 (x 1)))))
(test-error (expand '(and-let* (2))))
(test-error (expand '(and-let* ("s") 1)))
(test-error (expand '(and-let* (((f) 1)))))
(test-error (expand '(and-let* ((f x y)) 1)))
(test-error (expand '(and-let* x)))
;; The forms that are claws expand.
(test 1 (expand '(let ((x 1)) (and-let* (x)))))
(test 2 (expand '(and-let* ((x 1) ((positive? x)) (y (+ x 1))) y)))

;; The document's look-up.
(define (look-up key alist)
  (and-let* ((x (assq key alist))) (cdr x)))
(test 2 (look-up 'b '((a . 1) (b . 2))))
(test #f (look-up 'c '((a . 1) (b . 2))))

;; The document's read-char example, over a string port; its body ends with #t, as the value of
;; a set! is unspecified.
(define (fill-from port)
  (let ((some-str (make-string 3 #\-)) (i 0) (eof-seen #f))
    (let loop ()
      (when (or (and-let* ((c (read-char port))
                           ((not (eof-object? c))))
                  (string-set! some-str i c)
                  (set! i (+ 1 i))
                  #t)
                (begin (set! eof-seen #t) #f))
        (loop)))
    (list some-str i eof-seen)))
(test '("abc" 3 #t) (fill-from (open-input-string "abc")))

;; Bound variables needn't be unique.
(test 3 (and-let* ((x 1) (x (+ x 1)) (x (+ x 1))) x))

;; The body is a body: definitions, then expressions, after claws of each kind.
(test 12 (let ((y 3))
           (and-let* ((x 2) ((positive? x)) y)
             (define (twice n) (* 2 n))
             (define z (twice (* x y)))
             z)))

;; A continuation captured in a claw and resumed: the claws after it, and the body, run again.
(test '(1 #f)
      (let ((k #f) (results '()))
        (let ((r (and-let* ((x (call/cc (lambda (c) (set! k c) 1)))) x)))
          (set! results (cons r results))
          (if (= (length results) 1) (k #f))
          (reverse results))))

(test-end)
