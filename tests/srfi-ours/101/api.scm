;; SRFI 101, ours (tests/srfi-ours/README.md): every name (srfi 101) exports, on the SRFI document's
;; examples (shapes.scm compares them with R7RS's lists on every length up to 70), the argument
;; checks the SRFI asks for, for-each of several lists in order (where chibi's departs,
;; tests/diff/srfi-101-random-access-lists.scm), long lists, and continuations re-entered inside map
;; and for-each. The library is imported with a prefix, so R7RS's quote and lists stay the
;; program's; quote.scm imports it as the SRFI's test does.
(import (scheme base) (scheme cxr) (chibi test) (prefix (srfi 101) ra:))

;; A random-access list, and the random-access lists in it, as R7RS's lists, for comparing.
(define (linear x)
  (cond ((ra:pair? x) (cons (linear (ra:car x)) (linear (ra:cdr x))))
        ((vector? x) (vector-map linear x))
        (else x)))

(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define (ra-iota n) (ra:linear-access-list->random-access-list (iota n)))

(test-begin "srfi-101-api")

;; quote, on the SRFI's examples: quoted pairs are random-access pairs, the rest as R7RS's.
(test 'a (ra:quote a))
(test '#(a b c) (ra:quote #(a b c)))
(test '(+ 1 2) (linear (ra:quote (+ 1 2))))
(test #t (ra:pair? (ra:quote (+ 1 2))))
(test '(quote a) (linear (ra:quote (quote a))))
(test "abc" (ra:quote "abc"))
(test 145932 (ra:quote 145932))
(test '() (ra:quote ()))
(test #t (let ((v (ra:quote #((a b) c)))) (and (vector? v) (ra:pair? (vector-ref v 0)))))
(test '(a b . c) (linear (ra:quote (a b . c))))
(test '(1 #(2 (3)) 4) (linear (ra:quote (1 #(2 (3)) 4))))
(test #t (let ((f (lambda () (ra:quote (x))))) (eq? (f) (f))))

;; pair?, cons, car, cdr and their compositions.
(test '(#t #t #f #f #f) (list (ra:pair? (ra:cons 'a 'b)) (ra:pair? (ra:list 'a 'b 'c)) (ra:pair? '())
                              (ra:pair? '#(a b)) (ra:pair? (cons 1 2))))
(test '((a) ((a) b c d) ("a" b c) (a . 3) ((a b) . c))
      (map linear (list (ra:cons 'a '()) (ra:cons (ra:list 'a) (ra:list 'b 'c 'd)) (ra:cons "a" (ra:list 'b 'c))
                        (ra:cons 'a 3) (ra:cons (ra:list 'a 'b) 'c))))
(test '(a (a) 1) (list (ra:car (ra:list 'a 'b 'c)) (linear (ra:car (ra:list (ra:list 'a) 'b 'c 'd))) (ra:car (ra:cons 1 2))))
(test '((b c d) 2) (list (linear (ra:cdr (ra:list (ra:list 'a) 'b 'c 'd))) (ra:cdr (ra:cons 1 2))))
(test-error (ra:car '()))
(test-error (ra:cdr '()))
(test-error (ra:car (cons 1 2)))
(define tree
  (let build ((depth 4) (path '()))
    (if (= depth 0)
        (reverse path)
        (ra:cons (build (- depth 1) (cons 'a path)) (build (- depth 1) (cons 'd path))))))
(define r7-tree (linear tree))
(test (list (caar r7-tree) (cadr r7-tree) (cdar r7-tree) (cddr r7-tree))
      (map linear (list (ra:caar tree) (ra:cadr tree) (ra:cdar tree) (ra:cddr tree))))
(test (list (caaar r7-tree) (caadr r7-tree) (cadar r7-tree) (caddr r7-tree)
            (cdaar r7-tree) (cdadr r7-tree) (cddar r7-tree) (cdddr r7-tree))
      (map linear (list (ra:caaar tree) (ra:caadr tree) (ra:cadar tree) (ra:caddr tree)
                        (ra:cdaar tree) (ra:cdadr tree) (ra:cddar tree) (ra:cdddr tree))))
(test (list (caaaar r7-tree) (caaadr r7-tree) (caadar r7-tree) (caaddr r7-tree)
            (cadaar r7-tree) (cadadr r7-tree) (caddar r7-tree) (cadddr r7-tree))
      (map linear (list (ra:caaaar tree) (ra:caaadr tree) (ra:caadar tree) (ra:caaddr tree)
                        (ra:cadaar tree) (ra:cadadr tree) (ra:caddar tree) (ra:cadddr tree))))
(test (list (cdaaar r7-tree) (cdaadr r7-tree) (cdadar r7-tree) (cdaddr r7-tree)
            (cddaar r7-tree) (cddadr r7-tree) (cdddar r7-tree) (cddddr r7-tree))
      (map linear (list (ra:cdaaar tree) (ra:cdaadr tree) (ra:cdadar tree) (ra:cdaddr tree)
                        (ra:cddaar tree) (ra:cddadr tree) (ra:cdddar tree) (ra:cddddr tree))))

;; null? is R7RS's; list?, list, make-list, length, length<=?.
(test #t (eq? ra:null? null?))
(test '(#t #f #f) (list (ra:null? '()) (ra:null? (ra:cons 1 2)) (ra:null? 4)))
(test '(#t #t #f #f) (list (ra:list? (ra:list 'a 'b 'c)) (ra:list? '()) (ra:list? (ra:cons 'a 'b)) (ra:list? (list 1))))
(test '((a 7 c) ()) (list (linear (ra:list 'a (+ 3 4) 'c)) (ra:list)))
(test '(5 (0 0 0 0 0) (x x x) ()) (list (ra:length (ra:make-list 5)) (linear (ra:make-list 5 0)) (linear (ra:make-list 3 'x))
                                        (ra:make-list 0 'x)))
(test-error (ra:make-list -1 'x))
(test '(3 3 0) (list (ra:length (ra:list 'a 'b 'c)) (ra:length (ra:list 'a (ra:list 'b) (ra:list 'c))) (ra:length '())))
(test-error (ra:length (ra:cons 1 2)))
(test '(#t #t #t #f) (list (ra:length<=? 'not-a-list 0) (ra:length<=? (ra:cons 'a 'b) 0) (ra:length<=? (ra:cons 'a 'b) 1)
                           (ra:length<=? (ra:cons 'a 'b) 2)))

;; append, reverse.
(test '((x y) (a b c d) (a (b) (c)) (a b c . d) a)
      (list (linear (ra:append (ra:list 'x) (ra:list 'y))) (linear (ra:append (ra:list 'a) (ra:list 'b 'c 'd)))
            (linear (ra:append (ra:list 'a (ra:list 'b)) (ra:list (ra:list 'c))))
            (linear (ra:append (ra:list 'a 'b) (ra:cons 'c 'd))) (ra:append '() 'a)))
(test '(() (a) (1 2 3 4 5 6)) (list (ra:append) (linear (ra:append (ra:list 'a)))
                                    (linear (ra:append (ra:list 1 2) '() (ra:list 3) (ra:list 4 5 6)))))
(test-error (ra:append (ra:cons 1 2) (ra:list 3)))
(test '((c b a) ((e (f)) d (b c) a))
      (list (linear (ra:reverse (ra:list 'a 'b 'c)))
            (linear (ra:reverse (ra:list 'a (ra:list 'b 'c) 'd (ra:list 'e (ra:list 'f)))))))

;; list-tail, list-ref, list-set, list-ref/update.
(test '((a b c d) (c d) not-a-list) (list (linear (ra:list-tail (ra:list 'a 'b 'c 'd) 0))
                                          (linear (ra:list-tail (ra:list 'a 'b 'c 'd) 2)) (ra:list-tail 'not-a-list 0)))
(test 'c (ra:list-ref (ra:list 'a 'b 'c 'd) 2))
(test '(a b x d) (linear (ra:list-set (ra:list 'a 'b 'c 'd) 2 'x)))
(test '(9 (7 8 -9 10)) (call-with-values (lambda () (ra:list-ref/update (ra:list 7 8 9 10) 2 -))
                         (lambda (v l) (list v (linear l)))))
(test-error (ra:list-tail (ra:list 1 2) 3))
(test-error (ra:list-ref (ra:list 1 2) 2))
(test-error (ra:list-set (ra:list 1 2) 2 'x))
(test-error (ra:list-ref/update (ra:list 1 2) 5 -))
(test "list-ref: index out of range" (guard (e (#t (error-object-message e))) (ra:list-ref (ra:list 1 2) 2)))

;; map and for-each, one list and several.
(test '((b e h) (1 4 27 256 3125) (5 7 9))
      (list (linear (ra:map ra:cadr (ra:list (ra:list 'a 'b) (ra:list 'd 'e) (ra:list 'g 'h))))
            (linear (ra:map (lambda (n) (expt n n)) (ra:list 1 2 3 4 5)))
            (linear (ra:map + (ra:list 1 2 3) (ra:list 4 5 6)))))
(test '(() ()) (list (ra:map + '()) (ra:map + '() '())))
(test '#(0 1 4 9 16) (let ((v (make-vector 5))) (ra:for-each (lambda (i) (vector-set! v i (* i i))) (ra:list 0 1 2 3 4)) v))
(test (iota 20) (let ((acc '())) (ra:for-each (lambda (x) (set! acc (cons x acc))) (ra-iota 20)) (reverse acc)))
(test (map list (iota 20) (iota 20))
      (let ((acc '())) (ra:for-each (lambda (x y) (set! acc (cons (list x y) acc))) (ra-iota 20) (ra-iota 20)) (reverse acc)))
(test-error (ra:map + (ra:list 1 2) (ra:list 1 2 3)))
(test-error (ra:map + (ra:list 1 2) '()))
(test-error (ra:for-each + (ra:list 1 2 3) (ra:list 1 2)))

;; The conversions.
(test '(() () (1 2 3) (1 2 3))
      (list (ra:random-access-list->linear-access-list '()) (ra:linear-access-list->random-access-list '())
            (ra:random-access-list->linear-access-list (ra:list 1 2 3))
            (linear (ra:linear-access-list->random-access-list (list 1 2 3)))))

;; Long lists: list-ref and list-set in O(log n), the conversions, append and reverse in loops.
(define n 200000)
(define big (ra-iota n))
(test (list n 0 (- n 1) 123456) (list (ra:length big) (ra:car big) (ra:list-ref big (- n 1)) (ra:list-ref big 123456)))
(test 'x (ra:list-ref (ra:list-set big 99999 'x) 99999))
(test (- n 1) (ra:car (ra:list-tail big (- n 1))))
(test (iota n) (ra:random-access-list->linear-access-list big))
(test (* 2 n) (ra:length (ra:append big big)))
(test (- n 1) (ra:car (ra:reverse big)))

;; Continuations captured inside map's and for-each's walks of the trees, re-entered after they
;; returned: the lists they built before stay as they were.
(test '((0 1 20 3 4) (0 1 2 3 4))
      (let ((k #f) (results '()))
        (let ((r (ra:map (lambda (x) (if (= x 2) (call/cc (lambda (c) (set! k c) x)) x)) (ra-iota 5))))
          (set! results (cons (linear r) results))
          (if (= (length results) 1) (k 20))
          results)))
(test '(0 1 2 3 4 2 3 4)
      (let ((k #f) (seen '()))
        (ra:for-each (lambda (x) (if (= x 2) (call/cc (lambda (c) (set! k c)))) (set! seen (cons x seen))) (ra-iota 5))
        (if (= (length seen) 5) (k #f))
        (reverse seen)))

(test-end "srfi-101-api")
