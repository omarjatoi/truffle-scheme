;; What generators.scm and generators-2.scm share, which each includes: one program of tests compiled at
;; once for more than a minute on the executors, now two (tests/srfi-ours/README.md).

(define (every-of pred lst)
  (or (null? lst) (and (pred (car lst)) (every-of pred (cdr lst)))))

(define (memv-pred pred lst)
  (and (pair? lst) (or (pred (car lst)) (memv-pred pred (cdr lst)))))

;; The members of wanted that occur in lst (memv), in wanted's order.
(define (filter-in wanted lst)
  (let loop ((wanted wanted) (acc '()))
    (cond ((null? wanted) (reverse acc))
          ((memv (car wanted) lst) (loop (cdr wanted) (cons (car wanted) acc)))
          (else (loop (cdr wanted) acc)))))

(define (filter-pred pred lst)
  (cond ((null? lst) '())
        ((pred (car lst)) (cons (car lst) (filter-pred pred (cdr lst))))
        (else (filter-pred pred (cdr lst)))))

(define (string-index s c)
  (let loop ((i 0))
    (and (< i (string-length s))
         (if (char=? c (string-ref s i)) i (loop (+ i 1))))))

(define (in-range? lo hi) (lambda (x) (and (<= lo x) (< x hi))))

(define (draws gen) (generator->list gen 2000))

;; A source in the state random-source-pseudo-randomize! gives it for i and j.
(define (source-at i j)
  (let ((s (make-random-source)))
    (random-source-pseudo-randomize! s i j)
    s))

;; Each point's norm, its coordinates divided by the axes'.
(define (norm v a)
  (let loop ((i 0) (sum 0.))
    (if (= i (vector-length v))
        (sqrt sum)
        (loop (+ i 1) (+ sum (square (/ (vector-ref v i) (vector-ref a i))))))))
