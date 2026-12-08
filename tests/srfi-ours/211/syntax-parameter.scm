;; Tests of SRFI 211's (srfi 211 syntax-parameter) (ours): its define-syntax-parameter and
;; syntax-parameterize, which "are defined in SRFI 139", from SRFI 139's examples (forever and
;; abort, lambda^ and return), with what SRFI 139 says of them: the default transformer outside a
;; syntax-parameterize, the binding adjusted rather than shadowed, and the same bindings as
;; (srfi 139)'s.
(import (scheme base)
        (srfi 64)
        (srfi 211 syntax-parameter)
        (prefix (srfi 139) srfi-139:))

(test-begin "srfi-211-syntax-parameter")

;; SRFI 139's first example.
(define-syntax-parameter abort
  (syntax-rules ()
    ((_ . _) (syntax-error "abort used outside of a loop"))))

(define-syntax forever
  (syntax-rules ()
    ((forever body1 body2 ...)
     (call-with-current-continuation
      (lambda (escape)
        (syntax-parameterize
            ((abort
              (syntax-rules ()
                ((abort value (... ...))
                 (escape value (... ...))))))
          (let loop ()
            body1 body2 ... (loop))))))))

(test-equal "forever and abort" 10
  (let ((i 0))
    (forever
     (set! i (+ 1 i))
     (when (= i 10)
       (abort)))
    i))

(test-equal "abort returns its values" '(done 3)
  (let ((i 0))
    (call-with-values
        (lambda () (forever (set! i (+ i 1)) (when (= i 3) (abort 'done i))))
      list)))

;; SRFI 139's second example.
(define-syntax-parameter return
  (syntax-rules ()
    ((_ . _) (syntax-error "return used outside of a lambda^"))))

(define-syntax lambda^
  (syntax-rules ()
    ((lambda^ formals body1 body2 ...)
     (lambda formals
       (call-with-current-continuation
        (lambda (escape)
          (syntax-parameterize
              ((return
                (syntax-rules ()
                  ((return value (... ...))
                   (escape value (... ...))))))
            body1 body2 ...)))))))

(define product
  (lambda^ (list)
    (let loop ((list list) (n 1))
      (cond ((null? list) n)
            ((zero? (car list)) (return 0))
            (else (loop (cdr list) (* n (car list))))))))

(test-equal "lambda^ and return" '(0 6 1)
  (list (product '(1 2 3 0 5)) (product '(1 2 3)) (product '())))

;; The default, and nesting.
(define-syntax-parameter it
  (syntax-rules ()
    ((_) 'default)))

(test-equal "the default outside" 'default (it))

(test-equal "the adjusted transformer inside, the default after" '(new default)
  (list (syntax-parameterize ((it (syntax-rules () ((_) 'new)))) (it))
        (it)))

(test-equal "the innermost adjustment" '(inner outer)
  (syntax-parameterize ((it (syntax-rules () ((_) 'outer))))
    (list (syntax-parameterize ((it (syntax-rules () ((_) 'inner))))
            (it))
          (it))))

;; Adjusted, not shadowed: a macro defined outside whose template uses it sees the adjustment
;; where it is used inside; a variable of the same name is another binding.
(define-syntax use-it
  (syntax-rules ()
    ((_) (it))))

(test-equal "a macro's template sees the adjustment" 'adjusted
  (syntax-parameterize ((it (syntax-rules () ((_) 'adjusted))))
    (use-it)))

(test-equal "a variable of the name is not the parameter" 'variable
  (syntax-parameterize ((it (syntax-rules () ((_) 'adjusted))))
    (let ((it (lambda () 'variable)))
      (it))))

;; (srfi 139)'s forms are the same bindings: its syntax-parameterize adjusts this library's
;; parameter.
(test-equal "the same bindings as (srfi 139)'s" 'srfi-139
  (srfi-139:syntax-parameterize ((it (syntax-rules () ((_) 'srfi-139))))
    (it)))

(test-end "srfi-211-syntax-parameter")
