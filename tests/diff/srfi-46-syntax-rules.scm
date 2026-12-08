;; M15-05: SRFI 46's syntax-rules, re-exported from (scheme base), against chibi's (srfi 46): a
;; custom ellipsis, hygienic as the SRFI's example requires, and tail patterns.
(import (scheme base) (scheme write) (srfi 46))

(define-syntax generate-temporaries
  (syntax-rules ()
    ((generate-temporaries ?origs ?k)
     (letrec-syntax
         ((aux (syntax-rules ::: ()
                 ((aux ?temps () (?k* ?env :::))
                  (?k* ?env ::: ?temps))
                 ((aux (?temp :::) (?x ?more :::) ?k*)
                  (aux (?temp ::: new-temp) (?more :::) ?k*)))))
       (aux () ?origs ?k)))))

(define-syntax my-letrec
  (syntax-rules ()
    ((my-letrec ((?var ?init) ...) ?body1 ?body2 ...)
     (let-syntax
         ((k (syntax-rules ::: ()
               ((k ((?var* ?init*) :::) (?body1* ?body2* :::) (?temp :::))
                (let ((?var* #f) :::)
                  (let ((?temp ?init*) :::)
                    (set! ?var* ?temp) :::
                    (let () ?body1* ?body2* :::)))))))
       (generate-temporaries (?var ...)
         (k ((?var ?init) ...) (?body1 ?body2 ...)))))))

(write (my-letrec ((even? (lambda (n) (if (= n 0) #t (odd? (- n 1)))))
                   (odd? (lambda (n) (if (= n 0) #f (even? (- n 1))))))
         (list (even? 100) (odd? 7))))
(newline)

(write (let-syntax
           ((f (syntax-rules ()
                 ((f ?e)
                  (let-syntax
                      ((g (syntax-rules ::: ()
                            ((g (??x ?e) (??y :::))
                             '((??x) ?e (??y) :::)))))
                    (g (1 2) (3 4)))))))
         (f :::)))
(newline)

(define-syntax foo
  (syntax-rules ()
    ((foo ?x ?y ... ?z) (list ?x (list ?y ...) ?z))))
(write (list (foo 1 2 3 4 5) (foo 1 2)))
(newline)

(define-syntax ends
  (syntax-rules ()
    ((ends #(?first ?middle ... ?last)) '(?first ?last))
    ((ends (?middle ... ?a ?b)) '(?a ?b))))
(write (list (ends #(1 2 3 4)) (ends #(1 2)) (ends (1 2 3 4)) (ends (a b))))
(newline)
