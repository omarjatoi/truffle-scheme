;; SRFI 134's immutable deques, compared with chibi-scheme's (srfi 134): construction, both ends,
;; the whole-deque operations, and that a deque stays as it was when another is made from it.
(import (scheme base) (scheme char) (scheme write) (srfi 134))

(define (show . xs)
  (for-each (lambda (x) (write x) (display " ")) xs)
  (newline))

(define (l dq) (ideque->list dq))

(define dq (ideque 1 2 3 4 5))
(show (l dq) (ideque? dq) (ideque? '(1 2)) (ideque-empty? dq) (ideque-empty? (ideque)))
(show (l (ideque-tabulate 5 (lambda (i) (* i i)))))
(show (l (ideque-unfold (lambda (n) (> n 4)) (lambda (n) (* 10 n)) (lambda (n) (+ n 1)) 0)))
(show (l (ideque-unfold-right (lambda (n) (> n 4)) (lambda (n) (* 10 n)) (lambda (n) (+ n 1)) 0)))
(show (l (list->ideque '(a b c))) (l (list->ideque '())))

;; Both ends, and persistence: dq is unchanged by what is made from it.
(show (ideque-front dq) (ideque-back dq))
(show (l (ideque-add-front dq 0)) (l (ideque-add-back dq 6)) (l dq))
(show (l (ideque-remove-front dq)) (l (ideque-remove-back dq)) (l dq))
(let loop ((d (ideque)) (i 0))
  (if (< i 10)
      (loop (if (even? i) (ideque-add-back d i) (ideque-add-front d i)) (+ i 1))
      (begin
        (show (l d) (ideque-length d))
        (let drain ((d d) (acc '()))
          (if (ideque-empty? d)
              (show (reverse acc))
              (drain (ideque-remove-back d) (cons (ideque-back d) acc)))))))

;; Indexing, taking and dropping.
(show (ideque-ref dq 0) (ideque-ref dq 4))
(show (l (ideque-take dq 2)) (l (ideque-take-right dq 2)) (l (ideque-drop dq 2)) (l (ideque-drop-right dq 2)))
(call-with-values (lambda () (ideque-split-at dq 3))
  (lambda (a b) (show (l a) (l b))))

;; Whole deques.
(show (ideque-length dq) (l (ideque-append dq (ideque 6 7) (ideque))) (l (ideque-reverse dq)))
(show (ideque-count odd? dq) (l (ideque-zip dq (ideque 'a 'b 'c))))
(show (l (ideque-map (lambda (x) (* x x)) dq)) (l (ideque-filter-map (lambda (x) (and (odd? x) (- x))) dq)))
(let ((acc '()))
  (ideque-for-each (lambda (x) (set! acc (cons x acc))) dq)
  (show acc))
(let ((acc '()))
  (ideque-for-each-right (lambda (x) (set! acc (cons x acc))) dq)
  (show acc))
(show (ideque-fold cons '() dq) (ideque-fold-right cons '() dq) (ideque-fold + 0 dq))
(show (l (ideque-append-map (lambda (x) (list x x)) (ideque 1 2 3))))
(show (l (ideque-filter odd? dq)) (l (ideque-remove odd? dq)))
(call-with-values (lambda () (ideque-partition odd? dq))
  (lambda (a b) (show (l a) (l b))))

;; Searching.
(show (ideque-find even? dq) (ideque-find-right even? dq) (ideque-find (lambda (x) (> x 9)) dq (lambda () 'none)))
(show (l (ideque-take-while (lambda (x) (< x 3)) dq)) (l (ideque-take-while-right (lambda (x) (> x 3)) dq)))
(show (l (ideque-drop-while (lambda (x) (< x 3)) dq)) (l (ideque-drop-while-right (lambda (x) (> x 3)) dq)))
(call-with-values (lambda () (ideque-span (lambda (x) (< x 3)) dq))
  (lambda (a b) (show (l a) (l b))))
(call-with-values (lambda () (ideque-break (lambda (x) (= x 3)) dq))
  (lambda (a b) (show (l a) (l b))))
(show (ideque-any (lambda (x) (and (> x 3) (* 10 x))) dq) (ideque-every (lambda (x) (and (> x 0) x)) dq)
      (ideque-any odd? (ideque)) (ideque-every odd? (ideque)))

;; Equality.
(show (ideque= = dq (ideque 1 2 3 4 5)) (ideque= = dq (ideque 1 2 3)) (ideque= eq?) (ideque= = (ideque) (ideque)))
(show (ideque= char-ci=? (ideque #\a #\b) (ideque #\A #\B) (ideque #\a #\B)))

;; Generators.
(let ((g (ideque->generator dq)))
  (let loop ((acc '()))
    (let ((x (g)))
      (if (eof-object? x)
          (show (reverse acc))
          (loop (cons x acc))))))
(let ((g (ideque->generator (ideque 'x 'y))))
  (show (l (generator->ideque g))))

;; A long deque, built from both ends and taken apart again.
(let* ((n 10000)
       (d (let loop ((d (ideque)) (i 0))
            (if (= i n) d (loop (ideque-add-back (ideque-add-front d (- i)) i) (+ i 1))))))
  (show (ideque-length d) (ideque-front d) (ideque-back d) (ideque-ref d n) (ideque-fold + 0 d))
  (let loop ((d d) (sum 0))
    (if (ideque-empty? d)
        (show sum)
        (loop (ideque-remove-front d) (+ sum (ideque-front d))))))
