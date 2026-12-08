;; SRFI 188 against chibi-scheme's: splicing-let-syntax and splicing-letrec-syntax splice their
;; forms into a body and the top level (definitions there are the enclosing context's), and are
;; let-syntax and letrec-syntax in an expression; let-syntax itself doesn't splice.
(import (scheme base) (scheme write) (srfi 188))

(define (show x) (write x) (newline))

;; At the top level: a definition among the forms is a top-level definition, a macro defined
;; there keeps using the splicing form's keyword, and the keyword is not visible outside.
(splicing-let-syntax ((twice (syntax-rules () ((_ e) (list e e)))))
  (define top (twice 1))
  (define-syntax four-times
    (syntax-rules () ((_ e) (append (twice e) (twice e))))))
(show top)
(show (four-times 'a))

(define twice 'variable)
(show twice)

(splicing-letrec-syntax ((count-down (syntax-rules ()
                                       ((_) '())
                                       ((_ x y ...) (cons 'x (count-down y ...))))))
  (define counted (count-down a b c)))
(show counted)

;; In a body.
(show (let ((x 'let-syntax))
        (let-syntax ()
          (define x 'splicing-let-syntax)
          #f)
        x))
(show (let ((x 'let-syntax))
        (splicing-let-syntax ()
          (define x 'splicing-let-syntax)
          #f)
        x))
(show (let ((x #t))
        (splicing-let-syntax ((f (syntax-rules () ((f) x))))
          (define x 3)
          (f))))
(show (let ()
        (splicing-let-syntax ((m (syntax-rules () ((_ v) (* v 10)))))
          (define (scale v) (m v)))
        (define y (scale 4))
        (+ y 2)))
(show (let ()
        (splicing-let-syntax ()
          (splicing-letrec-syntax ((m (syntax-rules () ((_) 'inner))))
            (define z (m))))
        z))

;; In an expression.
(show (splicing-let-syntax ((given-that (syntax-rules ()
                                          ((_ test stmt1 stmt2 ...)
                                           (if test (begin stmt1 stmt2 ...))))))
        (let ((if #t))
          (given-that if (set! if 'now))
          if)))
(show (+ 1 (splicing-letrec-syntax ((my-or (syntax-rules ()
                                             ((_) #f)
                                             ((_ e) e)
                                             ((_ e1 e2 ...) (let ((t e1)) (if t t (my-or e2 ...)))))))
             (my-or #f 7))))
