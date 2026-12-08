;; SRFI 2 against chibi-scheme's: and-let* with each kind of claw, an empty body and a body of
;; several forms, the document's examples, and an early #f that skips the claws after it. One
;; departure of chibi's is left out, which tests/srfi-ours/2/departures.scm checks of ours: chibi
;; takes a claw that is none of "(VARIABLE EXPRESSION) | (EXPRESSION) | BOUND-VARIABLE" as an
;; expression (its "Extension: in SRFI-2 this can only be a var ref"), where it is a syntax error
;; here.
(import (scheme base) (scheme write) (srfi 2))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

;; Claws of each kind, and no body.
(show (and-let* ()))
(show (and-let* () 1 2))
(show (and-let* ((x 1))))
(show (and-let* ((x #f))))
(show (and-let* ((1))))
(show (and-let* ((#f))))
(show (let ((x 'v)) (and-let* (x))))
(show (let ((x #f)) (and-let* (x))))
(show (and-let* ((x 1) (y 2))))
(show (and-let* ((x 1) ((> x 0)) (y (+ x 1))) (list x y)))
(show (and-let* ((x 1) ((< x 0)) (y (+ x 1))) (list x y)))

;; The body is a body.
(show (and-let* ((x 2)) (define y (* x x)) (+ x y)))
(show (and-let* ((x 2) (x (* x 10))) x))

;; The document's examples.
(define (look-up key alist)
  (and-let* ((x (assq key alist))) (cdr x)))
(show (look-up 'b '((a . 1) (b . 2))))
(show (look-up 'z '((a . 1) (b . 2))))
(define (compute-list) '(3 1 2))
(show (and-let* ((my-list (compute-list)) ((not (null? my-list)))) (apply + my-list)))
(define (parse token1 token2)
  (and-let* (((= 5 (string-length token1)))
             ((= 5 (string-length token2)))
             (n (string->number (string-append token1 token2)))
             ((positive? n)))
    n))
(show (parse "12345" "67890"))
(show (parse "1234" "67890"))
(show (parse "abcde" "67890"))

;; Evaluation stops at the first #f.
(define trace '())
(define (note x) (set! trace (cons x trace)) x)
(show (and-let* ((a (note 1)) ((note #f)) (b (note 2))) (note 'body)))
(show (reverse trace))
