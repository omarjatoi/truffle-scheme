;; SRFI 101 against chibi-scheme's: every name it exports, on the SRFI document's examples and a few
;; more, on lists long enough to hold several trees. The library is imported with a prefix, so
;; R7RS's names stay the program's, and each result is written through `show`, which turns
;; random-access lists into R7RS's: neither implementation's write shows them as lists (the SRFI
;; leaves their external representation unspecified). Left out, where the SRFI leaves it to the
;; implementation: the order map calls its procedure in, and what an error says. Left out, a
;; departure of chibi's, which tests/srfi-ours/101/api.scm checks of ours: its for-each of several
;; lists calls its procedure out of order, where the SRFI's applies it "in order from the first
;; element to the last" (the sample walked the trees with tree-map/n, whose node it builds from
;; arguments chibi evaluates right to left).
(import (scheme base) (scheme write) (prefix (srfi 101) ra:))

(define (linear x)
  (cond ((ra:pair? x) (cons (linear (ra:car x)) (linear (ra:cdr x))))
        ((pair? x) (cons (linear (car x)) (linear (cdr x))))
        ((vector? x) (vector-map linear x))
        (else x)))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write (linear expr)) (newline)))))

(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define (ra-iota n) (ra:linear-access-list->random-access-list (iota n)))

;; quote
(show (list (ra:quote a) (ra:quote #(a b c)) (ra:quote (+ 1 2)) (ra:quote (quote a)) (ra:quote "abc") (ra:quote ())))
(show (ra:pair? (ra:quote (+ 1 2))))
(show (ra:quote (1 #(2 (3)) (4 . 5))))
(show (let ((f (lambda () (ra:quote (x))))) (eq? (f) (f))))

;; Pairs
(show (list (ra:pair? (ra:cons 'a 'b)) (ra:pair? (ra:list 'a 'b 'c)) (ra:pair? '()) (ra:pair? '#(a b))))
(show (list (ra:cons 'a '()) (ra:cons (ra:list 'a) (ra:list 'b 'c 'd)) (ra:cons "a" (ra:list 'b 'c))
            (ra:cons 'a 3) (ra:cons (ra:list 'a 'b) 'c)))
(show (list (ra:car (ra:list 'a 'b 'c)) (ra:car (ra:list (ra:list 'a) 'b 'c 'd)) (ra:car (ra:cons 1 2))))
(show (list (ra:cdr (ra:list (ra:list 'a) 'b 'c 'd)) (ra:cdr (ra:cons 1 2))))
(define tree
  (let build ((depth 4) (path '()))
    (if (= depth 0)
        (reverse path)
        (ra:cons (build (- depth 1) (cons 'a path)) (build (- depth 1) (cons 'd path))))))
(show (list (ra:caar tree) (ra:cadr tree) (ra:cdar tree) (ra:cddr tree)))
(show (list (ra:caaar tree) (ra:caadr tree) (ra:cadar tree) (ra:caddr tree)
            (ra:cdaar tree) (ra:cdadr tree) (ra:cddar tree) (ra:cdddr tree)))
(show (list (ra:caaaar tree) (ra:caaadr tree) (ra:caadar tree) (ra:caaddr tree)
            (ra:cadaar tree) (ra:cadadr tree) (ra:caddar tree) (ra:cadddr tree)))
(show (list (ra:cdaaar tree) (ra:cdaadr tree) (ra:cdadar tree) (ra:cdaddr tree)
            (ra:cddaar tree) (ra:cddadr tree) (ra:cdddar tree) (ra:cddddr tree)))

;; Lists
(show (list (ra:null? '()) (ra:null? (ra:cons 1 2)) (ra:null? 4) (eq? ra:null? null?)))
(show (list (ra:list? (ra:list 'a 'b 'c)) (ra:list? '()) (ra:list? (ra:cons 'a 'b))))
(show (list (ra:list 'a (+ 3 4) 'c) (ra:list)))
(show (list (ra:length (ra:make-list 5)) (ra:make-list 5 0) (ra:make-list 0 'x) (ra:make-list 12 'y)))
(show (list (ra:length (ra:list 'a 'b 'c)) (ra:length (ra:list 'a (ra:list 'b) (ra:list 'c))) (ra:length '())
            (ra:length (ra-iota 100))))
(show (list (ra:length<=? 'not-a-list 0) (ra:length<=? (ra:cons 'a 'b) 0) (ra:length<=? (ra:cons 'a 'b) 1)
            (ra:length<=? (ra:cons 'a 'b) 2) (ra:length<=? (ra-iota 50) 50) (ra:length<=? (ra-iota 50) 51)))
(show (list (ra:append (ra:list 'x) (ra:list 'y)) (ra:append (ra:list 'a) (ra:list 'b 'c 'd))
            (ra:append (ra:list 'a (ra:list 'b)) (ra:list (ra:list 'c)))
            (ra:append (ra:list 'a 'b) (ra:cons 'c 'd)) (ra:append '() 'a)))
(show (ra:append (ra-iota 10) (ra-iota 5) '() (ra-iota 20)))
(show (list (ra:reverse (ra:list 'a 'b 'c)) (ra:reverse (ra:list 'a (ra:list 'b 'c) 'd (ra:list 'e (ra:list 'f))))))
(show (ra:reverse (ra-iota 30)))
(show (list (ra:list-tail (ra:list 'a 'b 'c 'd) 0) (ra:list-tail (ra:list 'a 'b 'c 'd) 2) (ra:list-tail 'not-a-list 0)))
(show (let ((l (ra-iota 40))) (map (lambda (k) (ra:list-tail l k)) (list 1 3 7 8 15 22 31 39 40))))
(show (let ((l (ra-iota 40))) (map (lambda (k) (ra:cons 'x (ra:list-tail l k))) (list 1 3 7 8 15 22 31 39))))
(show (ra:list-ref (ra:list 'a 'b 'c 'd) 2))
(show (let ((l (ra-iota 100))) (map (lambda (k) (ra:list-ref l k)) (iota 100))))
(show (ra:list-set (ra:list 'a 'b 'c 'd) 2 'x))
(show (let ((l (ra-iota 40))) (map (lambda (k) (ra:list-set l k 'x)) (list 0 1 6 7 14 15 21 30 39))))
(show (call-with-values (lambda () (ra:list-ref/update (ra:list 7 8 9 10) 2 -)) list))
(show (let ((l (ra-iota 40))) (map (lambda (k) (call-with-values (lambda () (ra:list-ref/update l k -)) list))
                                   (list 0 5 17 33 39))))

;; Mapping
(show (ra:map ra:cadr (ra:list (ra:list 'a 'b) (ra:list 'd 'e) (ra:list 'g 'h))))
(show (ra:map (lambda (n) (expt n n)) (ra:list 1 2 3 4 5)))
(show (ra:map + (ra:list 1 2 3) (ra:list 4 5 6)))
(show (ra:map + (ra-iota 25) (ra-iota 25) (ra-iota 25)))
(show (let ((v (make-vector 5))) (ra:for-each (lambda (i) (vector-set! v i (* i i))) (ra:list 0 1 2 3 4)) v))
(show (let ((acc '())) (ra:for-each (lambda (x) (set! acc (cons x acc))) (ra-iota 30)) acc))

;; Conversions
(show (list (ra:random-access-list->linear-access-list '()) (ra:linear-access-list->random-access-list '())))
(show (list (ra:random-access-list->linear-access-list (ra:list 1 2 3)) (ra:linear-access-list->random-access-list (list 1 2 3))))
(show (pair? (ra:random-access-list->linear-access-list (ra-iota 9))))
