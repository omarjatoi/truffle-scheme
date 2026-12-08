;; SRFI 101, ours (tests/srfi-ours/README.md): list-tail, list-ref, list-set, list-ref/update, the
;; conversions, length, reverse, append, map and make-list against R7RS's lists on lists of every
;; length up to 70, so every shape of the skew binary trees up to that size, the drop list-tail does
;; through them included. Apart from api.scm, so that neither takes long to compile at once
;; (Srfi's compile mode, the runner's limit per file).
(import (scheme base) (chibi test) (prefix (srfi 101) ra:))

;; A random-access list, and the random-access lists in it, as R7RS's lists, for comparing.
(define (linear x)
  (cond ((ra:pair? x) (cons (linear (ra:car x)) (linear (ra:cdr x))))
        ((vector? x) (vector-map linear x))
        (else x)))

(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define (ra-iota n) (ra:linear-access-list->random-access-list (iota n)))

(test-begin "srfi-101-shapes")

;; Against R7RS's lists, on every length up to 70 and every index: the sizes of the trees, so the
;; drops and updates through them, take every shape up to that size.
(define (every-index-agrees? n)
  (let ((l (iota n)) (r (ra-iota n)))
    (let loop ((k 0))
      (or (> k n)
          (and (equal? (list-tail l k) (linear (ra:list-tail r k)))
               (or (= k n)
                   (and (= (list-ref l k) (ra:list-ref r k))
                        (equal? (let ((c (list-copy l))) (list-set! c k 'x) c) (linear (ra:list-set r k 'x)))
                        (equal? (list k (let ((c (list-copy l))) (list-set! c k (- k)) c))
                                (call-with-values (lambda () (ra:list-ref/update r k -))
                                  (lambda (v u) (list v (linear u)))))))
               (loop (+ k 1)))))))
(test #t (let loop ((n 0)) (or (> n 70) (and (every-index-agrees? n) (loop (+ n 1))))))
(test #t (let loop ((n 0))
           (or (> n 70)
               (and (equal? (iota n) (ra:random-access-list->linear-access-list (ra-iota n)))
                    (= n (ra:length (ra-iota n)))
                    (ra:list? (ra-iota n))
                    (equal? (reverse (iota n)) (linear (ra:reverse (ra-iota n))))
                    (equal? (append (iota n) (iota n)) (linear (ra:append (ra-iota n) (ra-iota n))))
                    (equal? (map - (iota n)) (linear (ra:map - (ra-iota n))))
                    (equal? (make-list n 'x) (linear (ra:make-list n 'x)))
                    (ra:length<=? (ra-iota n) n)
                    (not (ra:length<=? (ra-iota n) (+ n 1)))
                    (loop (+ n 1))))))
(define (cons* a b l) (cons a (cons b l)))
;; A list-tail keeps cons's shape: consing onto it merges trees as onto any list.
(test #t (let loop ((n 0))
           (or (> n 40)
               (and (let each ((k 0))
                      (or (> k n)
                          (and (equal? (cons 'x (list-tail (iota n) k)) (linear (ra:cons 'x (ra:list-tail (ra-iota n) k))))
                               (equal? (cons* 'x 'y (list-tail (iota n) k))
                                       (linear (ra:cons 'x (ra:cons 'y (ra:list-tail (ra-iota n) k)))))
                               (each (+ k 1)))))
                    (loop (+ n 1))))))

(test-end "srfi-101-shapes")
