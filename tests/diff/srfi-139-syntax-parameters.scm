;; SRFI 139 against chibi-scheme's: syntax parameters' defaults, their adjustment by
;; syntax-parameterize for the expansion of its body (a macro's template use included), nesting,
;; and the SRFI's two examples.
(import (scheme base) (scheme write) (srfi 139))

(define-syntax-parameter abort
  (syntax-rules ()
    ((_ . _) (syntax-error "abort used outside of a loop"))))

(define-syntax forever
  (syntax-rules ()
    ((forever body1 body2 ...)
     (call-with-current-continuation
      (lambda (escape)
        (syntax-parameterize
            ((abort (syntax-rules ()
                      ((abort value (... ...)) (escape value (... ...))))))
          (let loop () body1 body2 ... (loop))))))))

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
              ((return (syntax-rules ()
                         ((return value (... ...)) (escape value (... ...))))))
            body1 body2 ...)))))))

(define-syntax-parameter it
  (syntax-rules ()
    ((_) 'default)))

(define-syntax use-it
  (syntax-rules ()
    ((_) (list 'via-macro (it)))))

(define (show label value)
  (write label)
  (display " ")
  (write value)
  (newline))

(show 'forever
      (let ((i 0))
        (forever (set! i (+ i 1)) (when (= i 10) (abort)))
        i))

(show 'abort-values
      (call-with-values
          (lambda () (let ((i 0)) (forever (set! i (+ i 1)) (when (= i 3) (abort 'done i)))))
        list))

(define product
  (lambda^ (list)
    (let loop ((list list) (n 1))
      (cond ((null? list) n)
            ((zero? (car list)) (return 0))
            (else (loop (cdr list) (* n (car list))))))))

(show 'lambda^ (list (product '(1 2 3 0 5)) (product '(1 2 3)) (product '())))

(show 'default (it))

(show 'adjusted
      (list (syntax-parameterize ((it (syntax-rules () ((_) 'new)))) (it))
            (it)))

(show 'nested
      (syntax-parameterize ((it (syntax-rules () ((_) 'outer))))
        (list (syntax-parameterize ((it (syntax-rules () ((_) 'inner)))) (it))
              (it))))

(show 'template
      (list (use-it)
            (syntax-parameterize ((it (syntax-rules () ((_) 'adjusted)))) (use-it))))

(show 'shadowed
      (syntax-parameterize ((it (syntax-rules () ((_) 'adjusted))))
        (let ((it (lambda () 'variable)))
          (it))))

(show 'body
      (syntax-parameterize ((it (syntax-rules () ((_ x) (* x 2)))))
        (define a (it 3))
        (define (f) (it a))
        (list a (f))))

(define (g)
  (define-syntax-parameter local (syntax-rules () ((_) 'local-default)))
  (list (local) (syntax-parameterize ((local (syntax-rules () ((_) 'local-new)))) (local))))

(show 'local (g))
