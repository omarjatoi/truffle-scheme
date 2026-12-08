;; SRFI 147 against chibi-scheme's: a transformer spec may be a keyword, an alias of it, or a
;; macro use that expands into a transformer spec, possibly after definitions in a begin, in
;; define-syntax, let-syntax and letrec-syntax, at the top level and in bodies.
(import (except (scheme base) define-syntax let-syntax letrec-syntax syntax-rules)
        (scheme write)
        (srfi 147))

(define (show x) (write x) (newline))

;; A custom transformer: a macro whose uses expand into a syntax-rules.
(define-syntax simple-syntax-rules
  (syntax-rules ()
    ((_ . rules) (syntax-rules () . rules))))

(define-syntax swap!
  (simple-syntax-rules
   ((_ a b) (let ((tmp a)) (set! a b) (set! b tmp)))))
(define p 1)
(define q 2)
(swap! p q)
(show (list p q))

;; One that expands into another custom transformer's use.
(define-syntax quoting-rules
  (simple-syntax-rules
   ((_ (pattern template) ...)
    (simple-syntax-rules (pattern '(quoted template)) ...))))
(define-syntax quoted-pair
  (quoting-rules
   ((_ x y) (x . y))))
(show (quoted-pair 1 2))

;; Keywords as transformer specs: aliases of a macro and of core syntax.
(define-syntax exchange! swap!)
(exchange! p q)
(show (list p q))
(define-syntax fn lambda)
(define-syntax when-true if)
(define-syntax def define)
(def (double n) (* 2 n))
(show ((fn (x) (when-true (> x 0) (double x) 'negative)) 21))
(show ((fn (x) (when-true (> x 0) (double x) 'negative)) -1))

;; A begin with definitions before the transformer spec, at the top level: the definitions are
;; the program's, and the transformer's template refers to them.
(define-syntax counter-rules
  (syntax-rules ()
    ((_ name)
     (begin
       (define count 0)
       (define (bump!) (set! count (+ count 1)) count)
       (syntax-rules () ((_) (bump!)))))))
(define-syntax tick (counter-rules tick))
(tick)
(tick)
(show (tick))

;; Not here: the same in a body, which crashes chibi-scheme 0.12 (a segmentation fault);
;; SrfiExpTest's definitionsBeforeTheSpec has it.

;; let-syntax: the specs are expanded outside the keywords' scope, so a keyword may be bound to
;; a transformer made by the outer binding of its own name (SRFI 147's test).
(show (let-syntax ((simple-syntax-rules (simple-syntax-rules ((_) 'inner))))
        (simple-syntax-rules)))
(show (let-syntax ((one (simple-syntax-rules ((_) 1)))
                   (two (simple-syntax-rules ((_) 2))))
        (list (one) (two))))

;; letrec-syntax: definitions in a begin, and keywords that refer to one another.
(define-syntax value-rules
  (syntax-rules ()
    ((_ v)
     (begin (define hidden v)
            (syntax-rules () ((_) hidden))))))
(show (* 21 (letrec-syntax ((two (value-rules 2))) (two))))
(show (letrec-syntax ((my-or (simple-syntax-rules
                              ((_) #f)
                              ((_ e) e)
                              ((_ e r ...) (let ((t e)) (if t t (my-or r ...)))))))
        (list (my-or) (my-or #f 3) (let ((t 5)) (my-or #f t)))))

;; A custom ellipsis passed through a custom transformer.
(define-syntax my-syntax-rules
  (syntax-rules ::: ()
    ((_ e l* rule :::) (syntax-rules e l* rule :::))))
(define-syntax listing
  (my-syntax-rules !!! ()
    ((_ a !!!) (list 'a !!!))))
(show (listing x y z))

;; The example from SRFI 147's specification: definitions spliced into the use's body.
(define-syntax syntax-rules*
  (syntax-rules ()
    ((syntax-rules* (literal ...) (pattern . templates) ...)
     (syntax-rules (literal ...) (pattern (begin . templates)) ...))))
(show (let-syntax ((foo (syntax-rules* ()
                          ((foo a b)
                           (define a 1)
                           (define b 2)))))
        (foo x y)
        (list x y)))
