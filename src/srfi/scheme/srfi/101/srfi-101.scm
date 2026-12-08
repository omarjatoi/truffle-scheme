;;;; SPDX-FileCopyrightText: 2009 David Van Horn
;;;;
;;;; SPDX-License-Identifier: MIT

;; Permission is hereby granted, free of charge, to any person obtaining
;; a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without restriction,
;; including without limitation the rights to use, copy, modify, merge,
;; publish, distribute, sublicense, and/or sell copies of the Software,
;; and to permit persons to whom the Software is furnished to do so,
;; subject to the following conditions:

;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.

;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. REMEMBER, THERE IS NO SCHEME UNDERGROUND. IN NO EVENT
;; SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
;; DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
;; OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR
;; THE USE OR OTHER DEALINGS IN THE SOFTWARE.

;; truffle-scheme (design.md D21): the body of the SRFI 101 repository's
;; srfi-101.sls (commit 3b7263ef4f82), David Van Horn's R6RS library (srfi
;; :101), ported to R7RS and included by srfi.101.procedures.sld; its quote,
;; with the table of quoted data it uses, is in quote.scm. What changed:
;; - The R6RS record definitions are R7RS's; bitwise-arithmetic-shift by -1
;;   is quotient by 2 (its arguments are positive); fold-right, from (rnrs
;;   lists), is a loop over the reversed arguments.
;; - car and cdr read the first tree directly, where upstream's went through
;;   its car+cdr, which nothing exports, and call-with-values (so car of a
;;   list whose first tree is a node allocated two pairs it dropped).
;; - The argument checks the SRFI asks for raise errors that name the
;;   procedure, where upstream asserted or let a record accessor fail: car and
;;   cdr of a non-pair, make-list of a count that is no exact natural number,
;;   length of a non-list, list-tail, list-ref, list-set
;;   and list-ref/update past the end of the chain, map and for-each of lists
;;   of different lengths.
;; - list-tail drops whole trees and then splits one, in O(log(min(k, n)))
;;   time as the SRFI asks, where upstream took k cdrs.
;; - length<=?, which the SRFI specifies and upstream left out, walks the
;;   trees' sizes in O(log(min(k, n))) time.
;; - append and random-access-list->linear-access-list loop over a reversed
;;   copy instead of recursing once per element (upstream's foldr), so they
;;   handle long lists.
;; - for-each of several lists walks the trees with tree-for-each/n, in
;;   order, where upstream built a tree of results with tree-map/n.
;; - null? is R7RS's, which (srfi 101) re-exports (design.md D21).

(define-record-type kons
  (make-kons size tree rest)
  kons?
  (size kons-size)
  (tree kons-tree)
  (rest kons-rest))

(define-record-type node
  (make-node val left right)
  node?
  (val node-val)
  (left node-left)
  (right node-right))

;; Nat -> Nat
(define (sub1 n) (- n 1))
(define (add1 n) (+ n 1))

;; [Tree X] -> X
(define (tree-val t)
  (if (node? t)
      (node-val t)
      t))

;; [X -> Y] [Tree X] -> [Tree Y]
(define (tree-map f t)
  (if (node? t)
      (make-node (f (node-val t))
                 (tree-map f (node-left t))
                 (tree-map f (node-right t)))
      (f t)))

;; [X -> Y] [Tree X] -> unspecified
(define (tree-for-each f t)
  (if (node? t)
      (begin (f (node-val t))
             (tree-for-each f (node-left t))
             (tree-for-each f (node-right t)))
      (f t)))

;; [X Y Z ... -> R] [List [Tree X] [Tree Y] [Tree Z] ...] -> [Tree R]
(define (tree-map/n f ts)
  (let recr ((ts ts))
    (if (and (pair? ts)
             (node? (car ts)))
        (make-node (apply f (map node-val ts))
                   (recr (map node-left ts))
                   (recr (map node-right ts)))
        (apply f ts))))

;; [X Y Z ... -> R] [List [Tree X] [Tree Y] [Tree Z] ...] -> unspecified
(define (tree-for-each/n f ts)
  (let recr ((ts ts))
    (if (and (pair? ts)
             (node? (car ts)))
        (begin (apply f (map node-val ts))
               (recr (map node-left ts))
               (recr (map node-right ts)))
        (apply f ts))))

;; Consumes n = 2^i-1 and produces 2^(i-1)-1.
;; Nat -> Nat
(define (half n)
  (quotient n 2))

;; Nat X -> [Tree X]
(define (tr:make-tree i x) ;; i = 2^j-1
  (let recr ((i i))
    (if (= 1 i)
        x
        (let ((n (recr (half i))))
          (make-node x n n)))))

;; Nat [Tree X] Nat [X -> X] -> X [Tree X]
(define (tree-ref/update mid t i f)
  (cond ((zero? i)
         (if (node? t)
             (values (node-val t)
                     (make-node (f (node-val t))
                                (node-left t)
                                (node-right t)))
             (values t (f t))))
        ((<= i mid)
         (let-values (((v* t*) (tree-ref/update (half (sub1 mid))
                                                (node-left t)
                                                (sub1 i)
                                                f)))
           (values v* (make-node (node-val t) t* (node-right t)))))
        (else
         (let-values (((v* t*) (tree-ref/update (half (sub1 mid))
                                                (node-right t)
                                                (sub1 (- i mid))
                                                f)))
           (values v* (make-node (node-val t) (node-left t) t*))))))

;; Special-cased above to avoid logarathmic amount of cons'ing
;; and any multi-values overhead.  Operates in constant space.
;; [Tree X] Nat Nat -> X
;; invariant: (= mid (half (sub1 (tree-count t))))
(define (tree-ref/a t i mid)
  (cond ((zero? i) (tree-val t))
        ((<= i mid)
         (tree-ref/a (node-left t)
                     (sub1 i)
                     (half (sub1 mid))))
        (else
         (tree-ref/a (node-right t)
                     (sub1 (- i mid))
                     (half (sub1 mid))))))

;; Nat [Tree X] Nat -> X
;; invariant: (= size (tree-count t))
(define (tree-ref size t i)
  (if (zero? i)
      (tree-val t)
      (tree-ref/a t i (half (sub1 size)))))

;; Nat [Tree X] Nat [X -> X] -> [Tree X]
(define (tree-update size t i f)
  (let recr ((mid (half (sub1 size))) (t t) (i i))
    (cond ((zero? i)
           (if (node? t)
               (make-node (f (node-val t))
                          (node-left t)
                          (node-right t))
               (f t)))
          ((<= i mid)
           (make-node (node-val t)
                      (recr (half (sub1 mid))
                            (node-left t)
                            (sub1 i))
                      (node-right t)))
          (else
           (make-node (node-val t)
                      (node-left t)
                      (recr (half (sub1 mid))
                            (node-right t)
                            (sub1 (- i mid))))))))

;; truffle-scheme: the chain of pairs LS without its first I elements, I below
;; the size S of its first tree T: the tree's root dropped, its two halves are
;; the first two trees of what remains, and the drop goes on in one of them
;; (Okasaki's drop). O(log S).
(define (tree-drop s t i rest)
  (if (zero? i)
      (make-kons s t rest)
      (let ((s/2 (half s)))
        (if (<= i s/2)
            (tree-drop s/2 (node-left t) (sub1 i) (make-kons s/2 (node-right t) rest))
            (tree-drop s/2 (node-right t) (- i 1 s/2) rest)))))

;; ------------------------
;; Random access lists

;; [RaListof X]
(define ra:null (quote ()))

;; [Any -> Boolean]
(define ra:pair? kons?)

;; X [RaListof X] -> [RaListof X]  /\
;; X Y -> [RaPair X Y]
(define (ra:cons x ls)
  (if (kons? ls)
      (let ((s (kons-size ls)))
        (if (and (kons? (kons-rest ls))
                 (= (kons-size (kons-rest ls))
                    s))
            (make-kons (+ 1 s s)
                       (make-node x
                                  (kons-tree ls)
                                  (kons-tree (kons-rest ls)))
                       (kons-rest (kons-rest ls)))
            (make-kons 1 x ls)))
      (make-kons 1 x ls)))

;; truffle-scheme: the error the SRFI's checks raise, naming the procedure.
(define (ra:error who message . irritants)
  (apply error (string-append (symbol->string who) ": " message) irritants))

;; [RaPair X Y] -> X
(define (ra:car p)
  (if (kons? p)
      (tree-val (kons-tree p))
      (ra:error 'car "argument is not a pair" p)))

;; [RaPair X Y] -> Y
(define (ra:cdr p)
  (cond ((not (kons? p)) (ra:error 'cdr "argument is not a pair" p))
        ((node? (kons-tree p))
         (let ((s* (half (kons-size p))))
           (make-kons s*
                      (node-left (kons-tree p))
                      (make-kons s*
                                 (node-right (kons-tree p))
                                 (kons-rest p)))))
        (else (kons-rest p))))

;; truffle-scheme: the error of an index past the end of the chain of pairs.
(define (ra:range-error who ls i)
  (ra:error who "index out of range" i))

;; [RaListof X] Nat [X -> X] -> X [RaListof X]
(define (ra:list-ref/update ls i f)
  (let recr ((xs ls) (j i))
    (if (not (kons? xs)) (ra:range-error 'list-ref/update ls i))
    (if (< j (kons-size xs))
        (let-values (((v* t*)
                      (tree-ref/update (half (sub1 (kons-size xs)))
                                       (kons-tree xs) j f)))
          (values v* (make-kons (kons-size xs)
                                t*
                                (kons-rest xs))))
        (let-values (((v* r*)
                      (recr (kons-rest xs)
                            (- j (kons-size xs)))))
          (values v* (make-kons (kons-size xs)
                                (kons-tree xs)
                                r*))))))

;; [RaListof X] Nat [X -> X] -> [RaListof X]
(define (ra:list-update who ls i f)
  (let recr ((xs ls) (j i))
    (if (not (kons? xs)) (ra:range-error who ls i))
    (let ((s (kons-size xs)))
      (if (< j s)
          (make-kons s (tree-update s (kons-tree xs) j f) (kons-rest xs))
          (make-kons s (kons-tree xs) (recr (kons-rest xs) (- j s)))))))

;; X ... -> [RaListof X]
(define (ra:list . xs)
  (let loop ((xs (reverse xs)) (ls ra:null))
    (if (pair? xs)
        (loop (cdr xs) (ra:cons (car xs) ls))
        ls)))

;; Nat X -> [RaListof X]
(define ra:make-list
  (case-lambda
   ((k) (ra:make-list k 0))
   ((k obj)
    (if (not (and (exact-integer? k) (>= k 0)))
        (ra:error 'make-list "argument is not an exact natural number" k))
    (let loop ((n k) (a ra:null))
      (cond ((zero? n) a)
            (else
             (let ((t (largest-skew-binary n)))
               (loop (- n t)
                     (make-kons t (tr:make-tree t obj) a)))))))))

;; A Skew is a Nat 2^k-1 with k > 0.

;; Skew -> Skew
(define (skew-succ t) (add1 (* 2 t)))

;; Computes the largest skew binary term t <= n.
;; Nat -> Skew
(define (largest-skew-binary n)
  (if (= 1 n)
      1
      (let* ((t (largest-skew-binary (half n)))
             (s (skew-succ t)))
        (if (> s n) t s))))

;; [Any -> Boolean]
;; Is x a PROPER list?
(define (ra:list? x)
  (or (null? x)
      (and (kons? x)
           (ra:list? (kons-rest x)))))

(define ra:caar (lambda (ls) (ra:car (ra:car ls))))
(define ra:cadr (lambda (ls) (ra:car (ra:cdr ls))))
(define ra:cddr (lambda (ls) (ra:cdr (ra:cdr ls))))
(define ra:cdar (lambda (ls) (ra:cdr (ra:car ls))))

(define ra:caaar (lambda (ls) (ra:car (ra:car (ra:car ls)))))
(define ra:caadr (lambda (ls) (ra:car (ra:car (ra:cdr ls)))))
(define ra:caddr (lambda (ls) (ra:car (ra:cdr (ra:cdr ls)))))
(define ra:cadar (lambda (ls) (ra:car (ra:cdr (ra:car ls)))))
(define ra:cdaar (lambda (ls) (ra:cdr (ra:car (ra:car ls)))))
(define ra:cdadr (lambda (ls) (ra:cdr (ra:car (ra:cdr ls)))))
(define ra:cdddr (lambda (ls) (ra:cdr (ra:cdr (ra:cdr ls)))))
(define ra:cddar (lambda (ls) (ra:cdr (ra:cdr (ra:car ls)))))

(define ra:caaaar (lambda (ls) (ra:car (ra:car (ra:car (ra:car ls))))))
(define ra:caaadr (lambda (ls) (ra:car (ra:car (ra:car (ra:cdr ls))))))
(define ra:caaddr (lambda (ls) (ra:car (ra:car (ra:cdr (ra:cdr ls))))))
(define ra:caadar (lambda (ls) (ra:car (ra:car (ra:cdr (ra:car ls))))))
(define ra:cadaar (lambda (ls) (ra:car (ra:cdr (ra:car (ra:car ls))))))
(define ra:cadadr (lambda (ls) (ra:car (ra:cdr (ra:car (ra:cdr ls))))))
(define ra:cadddr (lambda (ls) (ra:car (ra:cdr (ra:cdr (ra:cdr ls))))))
(define ra:caddar (lambda (ls) (ra:car (ra:cdr (ra:cdr (ra:car ls))))))
(define ra:cdaaar (lambda (ls) (ra:cdr (ra:car (ra:car (ra:car ls))))))
(define ra:cdaadr (lambda (ls) (ra:cdr (ra:car (ra:car (ra:cdr ls))))))
(define ra:cdaddr (lambda (ls) (ra:cdr (ra:car (ra:cdr (ra:cdr ls))))))
(define ra:cdadar (lambda (ls) (ra:cdr (ra:car (ra:cdr (ra:car ls))))))
(define ra:cddaar (lambda (ls) (ra:cdr (ra:cdr (ra:car (ra:car ls))))))
(define ra:cddadr (lambda (ls) (ra:cdr (ra:cdr (ra:car (ra:cdr ls))))))
(define ra:cddddr (lambda (ls) (ra:cdr (ra:cdr (ra:cdr (ra:cdr ls))))))
(define ra:cdddar (lambda (ls) (ra:cdr (ra:cdr (ra:cdr (ra:car ls))))))

;; [RaList X] -> Nat
(define (ra:length ls)
  (if (not (ra:list? ls)) (ra:error 'length "argument is not a list" ls))
  (let loop ((ls ls) (n 0))
    (if (kons? ls)
        (loop (kons-rest ls) (+ n (kons-size ls)))
        n)))

;; truffle-scheme: whether OBJ is a chain of at least K pairs, in
;; O(log(min(k, n))) time: whole trees until K is reached.
(define (ra:length<=? obj k)
  (let loop ((obj obj) (k k))
    (cond ((<= k 0) #t)
          ((kons? obj) (loop (kons-rest obj) (- k (kons-size obj))))
          (else #f))))

(define (make-foldl empty? first rest)
  (letrec ((f (lambda (cons empty ls)
                (if (empty? ls)
                    empty
                    (f cons
                       (cons (first ls) empty)
                       (rest ls))))))
    f))

;; [X Y -> Y] Y [RaListof X] -> Y
(define ra:foldl/1 (make-foldl null? ra:car ra:cdr))

;; truffle-scheme: the elements of the random-access list LS, reversed, as a
;; linear-access list, in a loop: what upstream's foldr recursed over.
(define (ra:reverse->linear who ls)
  (let loop ((ls ls) (acc '()))
    (cond ((kons? ls)
           (loop (kons-rest ls)
                 (let tree ((t (kons-tree ls)) (s (kons-size ls)) (acc acc))
                   (if (= s 1)
                       (cons t acc)
                       (let ((s/2 (half s)))
                         (tree (node-right t) s/2
                               (tree (node-left t) s/2 (cons (node-val t) acc))))))))
          ((null? ls) acc)
          (else (ra:error who "argument is not a list" ls)))))

;; [RaListof X] ... -> [RaListof X]
(define (ra:append . lss)
  (if (null? lss)
      ra:null
      (let loop ((rev (reverse lss)))
        (if (null? (cdr rev))
            (car rev)
            (let prepend ((xs (ra:reverse->linear 'append (cadr rev))) (tail (car rev)))
              (if (pair? xs)
                  (prepend (cdr xs) (ra:cons (car xs) tail))
                  (loop (cons tail (cddr rev)))))))))

;; [RaListof X] -> [RaListof X]
(define (ra:reverse ls)
  (ra:foldl/1 ra:cons ra:null ls))

;; [RaListof X] Nat -> [RaListof X]
(define (ra:list-tail ls i)
  (let loop ((xs ls) (j i))
    (cond ((zero? j) xs)
          ((not (kons? xs)) (ra:range-error 'list-tail ls i))
          ((< j (kons-size xs))
           (tree-drop (kons-size xs) (kons-tree xs) j (kons-rest xs)))
          (else (loop (kons-rest xs) (- j (kons-size xs)))))))

;; [RaListof X] Nat -> X
;; Special-cased above to avoid logarathmic amount of cons'ing
;; and any multi-values overhead.  Operates in constant space.
(define (ra:list-ref ls i)
  (let loop ((xs ls) (j i))
    (cond ((not (kons? xs)) (ra:range-error 'list-ref ls i))
          ((< j (kons-size xs))
           (tree-ref (kons-size xs) (kons-tree xs) j))
          (else (loop (kons-rest xs) (- j (kons-size xs)))))))

;; [RaListof X] Nat X -> [RaListof X]
(define (ra:list-set ls i v)
  (ra:list-update 'list-set ls i (lambda (_) v)))

;; truffle-scheme: the size of the first trees of LSS, the same in each, else
;; an error: lists of different lengths differ in their trees' sizes.
(define (ra:same-size who lss)
  (let ((s (kons-size (car lss))))
    (for-each (lambda (ls)
                (if (not (and (kons? ls) (= (kons-size ls) s)))
                    (ra:error who "lists of different lengths")))
              (cdr lss))
    s))

;; truffle-scheme: whether every list of LSS is empty.
(define (all-null? lss)
  (or (null? lss) (and (null? (car lss)) (all-null? (cdr lss)))))

;; [X ... -> y] [RaListof X] ... -> [RaListof Y]
;; Takes advantage of the fact that map produces a list of equal size.
(define ra:map
  (case-lambda
    ((f ls)
     (let recr ((ls ls))
       (if (kons? ls)
           (make-kons (kons-size ls)
                      (tree-map f (kons-tree ls))
                      (recr (kons-rest ls)))
           ra:null)))
    ((f . lss)
     (let recr ((lss lss))
       (cond ((null? (car lss))
              (if (not (all-null? lss)) (ra:error 'map "lists of different lengths"))
              ra:null)
             (else
              ;; IMPROVE ME: make one pass over lss.
              (make-kons (ra:same-size 'map lss)
                         (tree-map/n f (map kons-tree lss))
                         (recr (map kons-rest lss)))))))))

;; [X ... -> Y] [RaListof X] ... -> unspecified
(define ra:for-each
  (case-lambda
    ((f ls)
     (when (kons? ls)
       (tree-for-each f (kons-tree ls))
       (ra:for-each f (kons-rest ls))))
    ((f . lss)
     (let recr ((lss lss))
       (cond ((ra:pair? (car lss))
              (ra:same-size 'for-each lss)
              (tree-for-each/n f (map kons-tree lss))
              (recr (map kons-rest lss)))
             ((not (all-null? lss))
              (ra:error 'for-each "lists of different lengths")))))))

;; [RaListof X] -> [Listof X]
(define (ra:random-access-list->linear-access-list x)
  (reverse (ra:reverse->linear 'random-access-list->linear-access-list x)))

;; [Listof X] -> [RaListof X]
(define (ra:linear-access-list->random-access-list x)
  (let loop ((xs (reverse x)) (ls '()))
    (if (pair? xs)
        (loop (cdr xs) (ra:cons (car xs) ls))
        ls)))
