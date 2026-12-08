(import (scheme base) (scheme eval) (scheme write))

;; Rule 4 and the expander's memory: 20,000 nested let-syntax and letrec-syntax forms, each binding
;; a macro the innermost body uses, expanded through eval. Each level adds a scope to everything
;; inside it, so an identifier at depth d has d scopes: the sets share their structure, so the
;; expansion takes memory linear in the depth, not quadratic (design.md D3, "Scope sets").
;; `//tests:space` runs this under a small heap. Prints the sum of the two results.
(define depth 20000)

(define (nest keyword)
  (let loop ((i 0) (body '(m)))
    (if (= i depth)
        body
        (loop (+ i 1) (list keyword '((m (syntax-rules () ((_) 1)))) body)))))

(define env (environment '(scheme base)))
(display (* depth (+ (eval (nest 'let-syntax) env) (eval (nest 'letrec-syntax) env))))
(newline)
