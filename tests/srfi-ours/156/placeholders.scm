;; SRFI 156 (ours, beside its repository's examples, which predicate-combiners.scm runs): the
;; document's own examples; the placeholder renamed to SRFI 26's <>, as the SRFI means it to be
;; ("so that it can be renamed by the users who prefer to stick with the <> symbol from SRFI-26");
;; a program's own binding of _, which is no placeholder; the expansion's single evaluation of
;; each operand; and the syntax error of fewer than two arguments.
(import (scheme base) (scheme eval) (chibi test)
        (rename (only (srfi 156) _) (_ <>))
        (srfi 156))

(test-begin "srfi-156-placeholders")

;; The document's examples.
(define (taller-than? a b) (> (cdr a) (cdr b)))
(define john '(john . 180))
(define tom '(tom . 175))
(test #t (is john taller-than? tom))
(test #f (is tom taller-than? john))
(test #t ((is _ taller-than? tom) john))
(test #f ((is _ taller-than? john) tom))
(test #t (isnt 4 odd?))
(test #f ((isnt _ even?) 4))
(test #t ((is _ < _) 1 2))
(test #t (is 1 < 2 <= 2 < 3 exact?))

;; Each operand is evaluated once (in the order of the SRFI's expansion, which binds an operand
;; before the comparison to its left), and the conjunction stops at the first false comparison.
(test '(#t 3 #t)
      (let ((seen '()))
        (define (note x v) (set! seen (cons x seen)) v)
        (let ((r (is (note 'a 1) < (note 'b 2) < (note 'c 3))))
          (list r (length seen) (and (memq 'a seen) (memq 'b seen) (memq 'c seen) #t)))))
(test '(#f 2 #f)
      (let ((seen '()))
        (define (note x v) (set! seen (cons x seen)) v)
        (let ((r (is (note 'a 2) < (note 'b 1) < (note 'c 3))))
          (list r (length seen) (and (memq 'c seen) #t)))))

;; _ under the name <>: one binding, so the library's literal matches it.
(test '(1 0) (let loop ((l '(1 3 2 0)) (acc '()))
               (cond ((null? l) (reverse acc))
                     (((is <> < 2) (car l)) (loop (cdr l) (cons (car l) acc)))
                     (else (loop (cdr l) acc)))))
(test #t ((isnt <> < <>) 2 1))

;; A program's own _ is a variable, not a placeholder.
(test #t (let ((_ 1)) (is _ < 2)))

;; Fewer than two arguments: a syntax error.
(define (expand form) (eval form (environment '(scheme base) '(srfi 156))))
(test-error (expand '(is)))
(test-error (expand '(is 1)))
(test-error (expand '(isnt _)))

(test-end)
