;; SRFI 101, ours (tests/srfi-ours/README.md): a program that imports (srfi 101) as the SRFI's own
;; test does, (scheme base) without the names they both export, so that quote, 'datum, car, list
;; and the rest are the SRFI's; and its sublibraries, (srfi 101 procedures) and (srfi 101 syntax),
;; whose bindings are (srfi 101)'s.
(import (except (scheme base)
                quote pair? cons car cdr caar cadr cddr cdar
                null? list? list make-list length append reverse list-tail list-ref map for-each)
        (prefix (scheme base) r7:)
        (chibi test)
        (srfi 101)
        (prefix (srfi 101 procedures) p:)
        (prefix (srfi 101 syntax) s:))

(define (linear x)
  (if (pair? x) (r7:cons (linear (car x)) (linear (cdr x))) x))

(test-begin "srfi-101-quote")

;; 'datum is the SRFI's quote, so its pairs are random-access pairs.
(test #t (pair? '(1 2)))
(test #f (r7:pair? '(1 2)))
(test 'a (car '(a b)))
(test 3 (length '(1 2 3)))
(test 'c (list-ref '(a b c d) 2))
(test (r7:quote (b c)) (linear (cdr '(a b c))))
(test (r7:quote (a (b c) #(d (e)))) (let ((d '(a (b c) #(d (e))))) (r7:list (car d) (linear (cadr d)) (vector-map linear (caddr d)))))
(test (r7:quote (1 2 . 3)) (linear '(1 2 . 3)))
(test 'x 'x)
(test #t (let ((f (lambda () '(x y)))) (eq? (f) (f))))
(test #t (let ((f (lambda () '#((x))))) (eq? (f) (f))))
(test #t (null? '()))
(test #t (eq? null? r7:null?))

;; The procedures and quote from the sublibraries are (srfi 101)'s.
(test #t (r7:and (eq? car p:car) (eq? cons p:cons) (eq? list-set p:list-set) (eq? length<=? p:length<=?)
                 (eq? null? p:null?) (eq? random-access-list->linear-access-list p:random-access-list->linear-access-list)))
(test #t (p:pair? (s:quote (1))))
(test #t (let ((f (lambda () (s:quote (z))))) (eq? (f) (f))))

;; list, map, append and reverse of quoted lists.
(test (r7:quote (2 3 4)) (linear (map (lambda (x) (+ x 1)) '(1 2 3))))
(test (r7:quote (a b c d)) (linear (append '(a b) (list 'c) '(d))))
(test (r7:quote (3 2 1)) (linear (reverse '(1 2 3))))
(test (r7:quote (1 2 3)) (random-access-list->linear-access-list '(1 2 3)))

(test-end "srfi-101-quote")
