;; SRFI 116 against chibi-scheme's: every name it exports but those below, on the SRFI document's
;; examples where it has them. chibi's ipairs are its immutable pairs, so they are pairs there and
;; records here, and neither writes the other's way: each result is written through `show`, which
;; turns ipairs into pairs (descending into pairs and vectors too).
;;
;; Left out, where the two differ by design: whether an R7RS pair or a quoted list is an ipair
;; (ipair?, ilist?, not-ipair? of one, and the procedures given one where the SRFI says ipairs);
;; equal? of two ipairs (the SRFI's note asks that it descend into them; here the library's
;; procedures that default to equal? do, but equal? itself doesn't); and iapply with no ilist.
;;
;; Left out, chibi's departures, which tests/srfi-ours/116/departures.scm checks of ours, with the
;; SRFI's text:
;; - iappend with a dotted last argument: "(iappend (iq a b) (ipair 'c 'd)) => (a b c . d)" and
;;   "(iappend '() 'a) => a"; chibi's gives (a b c) and ().
;; - ilist-comparator: "Two non-empty ilists are compared by comparing their icars. If the icars
;;   are not equal when compared using default-comparator, then the result is the result of that
;;   comparison"; chibi's finds (1 2) no less than (1 3).
;; - make-ilist-comparator, "a comparator suitable for comparing ilists using element-comparator
;;   to compare the elements": chibi's is SRFI 128's make-list-comparator, which takes five
;;   arguments, so it fails on one.
;; - make-improper-ilist-comparator, "the empty list precedes all ipairs, which precede all other
;;   objects": chibi's is that make-list-comparator too.
;; - make-ipair-comparator, which the SRFI defines (2016) and chibi doesn't export.
(import (scheme base) (scheme write) (srfi 116) (srfi 128))

(define (norm x)
  (cond ((ipair? x) (cons (norm (icar x)) (norm (icdr x))))
        ((pair? x) (cons (norm (car x)) (norm (cdr x))))
        ((vector? x) (vector-map norm x))
        (else x)))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write (norm expr)) (newline)))))

(define-syntax show-values
  (syntax-rules ()
    ((_ expr) (show (call-with-values (lambda () expr) list)))))

;; Constructors
(show (ipair 'a '()))
(show (ipair (iq a) (iq b c d)))
(show (ipair "a" (iq b c)))
(show (ipair 'a 3))
(show (ipair (iq a b) 'c))
(show (ilist 'a (+ 3 4) 'c))
(show (ilist))
(show (xipair (iq b c) 'a))
(show (ipair* 1 2 3 4))
(show (ipair* 1))
(show (make-ilist 4 'c))
(show (ilength (make-ilist 3)))
(show (ilist-tabulate 4 values))
(show (let* ((a (iq 1 2 3)) (b (ilist-copy a))) (list b (eq? a b))))
(show (ilist-copy (ipair* 1 2 3)))
(show (iiota 5))
(show (iiota 5 0 -1))
(show (iiota 5 1/2 1/3))
(show (iq a (b c) d))
(show (iq))

;; Predicates
(show (list (ipair? (ipair 'a 'b)) (ipair? (iq a b c)) (ipair? '()) (ipair? '#(a b)) (ipair? 7) (ipair? 'a)))
(show (list (proper-ilist? '()) (proper-ilist? (iq a b)) (proper-ilist? (ipair 1 2)) (proper-ilist? 5)))
(show (list (ilist? '()) (ilist? (iq a b)) (ilist? (ipair 1 2))))
(show (list (dotted-ilist? (ipair 1 2)) (dotted-ilist? 5) (dotted-ilist? '()) (dotted-ilist? (iq 1 2))))
(show (list (not-ipair? (ipair 1 2)) (not-ipair? 5) (not-ipair? '())))
(show (list (null-ilist? '()) (null-ilist? (iq 1))))
(show (list (ilist= eq?) (ilist= eq? (iq a)) (ilist= = (iq 1 2 3) (iq 1 2 3) (iq 1 2 3))
            (ilist= = (iq 1 2 3) (iq 1 2)) (ilist= = (iq 1 2) (iq 1 3))))

;; Selectors
(show (list (icar (iq a b c)) (icdr (iq a b c))))
(show (list (icar (iq (a) b c d)) (icdr (iq (a) b c d))))
(show (list (icar (ipair 1 2)) (icdr (ipair 1 2))))
;; A tree of ipairs four deep, each leaf the path to it (a for icar, d for icdr) as a list.
(define tree
  (let build ((depth 4) (path '()))
    (if (= depth 0)
        (reverse path)
        (ipair (build (- depth 1) (cons 'a path)) (build (- depth 1) (cons 'd path))))))
(show (list (icaar tree) (icadr tree) (icdar tree) (icddr tree)))
(show (list (icaaar tree) (icaadr tree) (icadar tree) (icaddr tree)
            (icdaar tree) (icdadr tree) (icddar tree) (icdddr tree)))
(show (list (icaaaar tree) (icaaadr tree) (icaadar tree) (icaaddr tree)
            (icadaar tree) (icadadr tree) (icaddar tree) (icadddr tree)))
(show (list (icdaaar tree) (icdaadr tree) (icdadar tree) (icdaddr tree)
            (icddaar tree) (icddadr tree) (icdddar tree) (icddddr tree)))
(show (ilist-ref (iq a b c d) 2))
(define ten (iq 1 2 3 4 5 6 7 8 9 10))
(show (list (ifirst ten) (isecond ten) (ithird ten) (ifourth ten) (ififth ten)
            (isixth ten) (iseventh ten) (ieighth ten) (ininth ten) (itenth ten)))
(show-values (icar+icdr (ipair 1 2)))
(show (list (itake (iq a b c d e) 2) (idrop (iq a b c d e) 2) (ilist-tail (iq a b c d e) 2)))
(show (list (itake (ipair 1 (ipair 2 (ipair 3 'd))) 2) (idrop (ipair 1 (ipair 2 (ipair 3 'd))) 2)
            (itake (ipair 1 (ipair 2 (ipair 3 'd))) 3) (idrop (ipair 1 (ipair 2 (ipair 3 'd))) 3)))
(show (list (itake-right (iq a b c d e) 2) (idrop-right (iq a b c d e) 2)))
(show (list (itake-right (ipair 1 (ipair 2 (ipair 3 'd))) 2) (idrop-right (ipair 1 (ipair 2 (ipair 3 'd))) 2)
            (itake-right (ipair 1 (ipair 2 (ipair 3 'd))) 0) (idrop-right (ipair 1 (ipair 2 (ipair 3 'd))) 0)))
(show-values (isplit-at (iq a b c d e f g h) 3))
(show (list (ilast (iq a b c)) (last-ipair (iq a b c))))

;; Miscellaneous
(show (list (ilength '()) (ilength (iq a b c))))
(show (list (iappend (iq x) (iq y)) (iappend (iq a) (iq b c d)) (iappend (iq a (b)) (iq (c)))))
(show (list (iappend (iq x y)) (iappend)))
(show (iconcatenate (iq (a b) (c) () (d e f))))
(show (list (ireverse (iq a b c)) (ireverse (iq a (b c) d (e (f)))) (ireverse '())))
(show (iappend-reverse (iq c b a) (iq d e)))
(show (izip (iq one two three) (iq 1 2 3) (iq odd even odd even odd even odd even)))
(show (izip (iq 1 2 3)))
(show (iunzip1 (iq (1) (2) (3))))
(show-values (iunzip2 (iq (1 one) (2 two) (3 three))))
(show-values (iunzip3 (iq (1 one a) (2 two b))))
(show-values (iunzip4 (iq (1 one a x) (2 two b y))))
(show-values (iunzip5 (iq (1 one a x p) (2 two b y q))))
(show (list (icount even? (iq 3 1 4 1 5 9 2 5 6)) (icount < (iq 1 2 4 8) (iq 2 4 6 8 10 12 14 16))))

;; Fold, unfold and map
(show (ifold + 0 (iq 1 2 3 4)))
(show (ifold ipair '() (iq a b c)))
(show (ifold ipair* '() (iq a b c) (iq 1 2 3 4 5)))
(show (ifold-right ipair '() (iq a b c)))
(show (ifold-right ipair* '() (iq a b c) (iq 1 2 3 4 5)))
(show (ipair-fold ipair '() (iq a b c)))
(show (ipair-fold-right ipair '() (iq a b c)))
(show (ipair-fold (lambda (a b acc) (ipair (ipair (icar a) (icar b)) acc)) '() (iq 1 2 3) (iq x y)))
(show (list (ireduce + 0 (iq 1 2 3 4)) (ireduce + 0 '()) (ireduce max 0 (iq 3 9 2))))
(show (list (ireduce-right iappend '() (iq (1 2) (3) (4 5))) (ireduce-right + 0 '())))
(show (iunfold (lambda (x) (> x 10)) (lambda (x) (* x x)) (lambda (x) (+ x 1)) 1))
(show (iunfold null-ilist? icar icdr (iq 1 2 3) (lambda (x) 'end)))
(show (iunfold-right zero? (lambda (x) (* x x)) (lambda (x) (- x 1)) 10))
(show (iunfold-right null-ilist? icar icdr (iq 1 2 3) (iq 4 5)))
(show (imap icadr (iq (a b) (d e) (g h))))
(show (imap (lambda (n) (expt n n)) (iq 1 2 3 4 5)))
(show (imap + (iq 1 2 3) (iq 4 5 6)))
(show (imap + (iq 3 1 4 1) (iq 1 5 9)))
(show (let ((v (make-vector 5)))
        (ifor-each (lambda (i) (vector-set! v i (* i i))) (iq 0 1 2 3 4))
        v))
(show (let ((acc '())) (ifor-each (lambda (a b) (set! acc (cons (list a b) acc))) (iq 1 2 3) (iq x y)) acc))
(show (iappend-map (lambda (x) (ilist x (- x))) (iq 1 3 8)))
(show (iappend-map (lambda (x y) (ilist x y)) (iq 1 2) (iq a b c)))
(show (let ((acc '())) (ipair-for-each (lambda (p) (set! acc (cons (ilist->list p) acc))) (iq a b c)) acc))
(show (ifilter-map (lambda (x) (and (number? x) (* x x))) (iq a 1 b 3 c 7)))
(show (ifilter-map (lambda (x y) (and (< x y) (+ x y))) (iq 1 5 2) (iq 3 4 9)))
(show (let ((count 0)) (imap-in-order (lambda (x) (set! count (+ count 1)) (list x count)) (iq a b c))))

;; Filtering and partitioning
(show (ifilter even? (iq 0 7 8 8 43 -4)))
(show-values (ipartition symbol? (iq one 2 3 four five 6)))
(show (iremove even? (iq 0 7 8 8 43 -4)))

;; Searching
(show (list (ifind even? (iq 1 2 3)) (ifind even? (iq 1 7 3)) (ifind even? (iq 3 1 4 1 5 9))))
(show (list (ifind-tail even? (iq 3 1 37 -8 -5 0 0)) (ifind-tail even? (iq 3 1 37 -5))))
(show (list (iany even? (iq 1 2 3)) (iany even? (iq 1 7 3)) (iany integer? (iq a 3 b 2.7))
            (iany integer? (iq a 3.1 b 2.7)) (iany < (iq 3 1 4 1 5) (iq 2 7 1 8 2))))
(show (list (ievery even? (iq 2 4 6)) (ievery even? (iq 2 3 6)) (ievery even? '())
            (ievery (lambda (x) (* x x)) (iq 1 2 3)) (ievery < (iq 1 2) (iq 2 3 0)) (ievery < (iq 1 2) (iq 2 1))))
(show (list (ilist-index even? (iq 3 1 4 1 5 9)) (ilist-index < (iq 3 1 4 1 5 9 2 5 6) (iq 2 7 1 8 2))
            (ilist-index = (iq 3 1 4 1 5 9 2 5 6) (iq 2 7 1 8 2))))
(show (list (itake-while even? (iq 2 18 3 10 22 9)) (idrop-while even? (iq 2 18 3 10 22 9))))
(show-values (ispan even? (iq 2 18 3 10 22 9)))
(show-values (ibreak even? (iq 3 1 4 1 5 9)))
(show (list (imemq 'a (iq a b c)) (imemq 'b (iq a b c)) (imemq 'a (iq b c d))
            (imemq (list 'a) (ilist 'b '(a) 'c)) (imember (list 'a) (ilist 'b '(a) 'c))
            (imemv 101 (iq 100 101 102)) (imember 3 (iq 1 2 3 4) <)))

;; Deleting
(show (list (idelete 3 (iq 1 3 2 3)) (idelete 5 (iq 1 3 6 9) <)))
(show (list (idelete-duplicates (iq a b a c a b c z))
            (idelete-duplicates (ilist (ipair 'a 3) (ipair 'b 7) (ipair 'a 9) (ipair 'c 1))
                                (lambda (x y) (eq? (icar x) (icar y))))))

;; Association lists
(define e (iq (a 1) (b 2) (c 3)))
(show (list (iassq 'a e) (iassq 'b e) (iassq 'd e) (iassv 5 (iq (2 3) (5 7) (11 13)))
            (iassoc 2.0 (iq (1 1) (2 4) (3 9)) =) (iassoc 5 (iq (2 3) (5 7) (11 13)) <)))
(show (ialist-cons 'z 26 e))
(show (list (ialist-delete 'b e) (ialist-delete 2 (iq (1 . a) (2 . b) (3 . c)) <)))

;; Replacement and conversion
(show (list (replace-icar (ipair 1 2) 'a) (replace-icdr (ipair 1 2) 'b)))
(show (list (ipair? (pair->ipair (cons 1 2))) (icar (pair->ipair (cons 1 2))) (pair? (ipair->pair (ipair 1 2)))
            (ipair->pair (ipair 1 2))))
(show (list (list->ilist (list 1 2 3)) (ipair? (list->ilist (list 1 2 3))) (list->ilist (cons 1 (cons 2 3)))))
(show (list (ilist->list (iq 1 2 3)) (pair? (ilist->list (iq 1 2 3))) (ilist->list (ipair* 1 2 3))))
(show (let ((t (tree->itree (list 1 (list 2 3) (vector (list 4)))))) (list (ipair? (icadr t)) (vector? (icaddr t)) t)))
(show (let ((t (itree->tree (iq 1 (2 3))))) (list (pair? t) (pair? (cadr t)) t)))
(show (let ((t (gtree->itree (list 1 (ilist 2 (list 3)))))) (list (ipair? (icar (icdr (icar (icdr t))))) t)))
(show (let ((t (gtree->tree (ilist 1 (list 2 (ilist 3)))))) (list (pair? (car (cdr (car (cdr t))))) t)))

;; Procedure application
(show (list (iapply + (iq 1 2 3)) (iapply + 1 2 (iq 3 4)) (iapply list 'a (iq))))

;; Comparators
(show (list (comparator? ipair-comparator) (comparator-test-type ipair-comparator (ipair 1 2))
            (=? ipair-comparator (ipair 1 2) (ipair 1 2)) (<? ipair-comparator (ipair 1 2) (ipair 1 3))
            (<? ipair-comparator (ipair 1 9) (ipair 2 0)) (>? ipair-comparator (ipair 2 2) (ipair 1 3))))
(define rev-int (make-comparator integer? = > (lambda (x) 0)))
(show (let ((c (make-icar-comparator rev-int)))
        (list (=? c (ipair 1 'a) (ipair 1 'b)) (<? c (ipair 2 'a) (ipair 1 'a)))))
(show (let ((c (make-icdr-comparator rev-int)))
        (list (=? c (ipair 'a 1) (ipair 'b 1)) (<? c (ipair 'a 2) (ipair 'a 1)))))
