;; SRFI 133, what tests/diff/srfi-133-vectors.scm can't compare with chibi-scheme: the cases where
;; chibi departs from the SRFI (that file's header gives its text), what changed from the sample
;; implementation (133/vectors-impl.scm), the errors it signals, a continuation re-entered inside
;; its loops, and long vectors. Its import is a check too: (scheme base) and (srfi 133) both
;; export vector-map, vector-copy and the rest, which must be one binding each (R7RS 5.2).
(import (scheme base) (scheme eval) (chibi test) (srfi 133))

(test-begin "srfi-133-departures")

;; The R7RS procedures SRFI 133 names are R7RS's own bindings, re-exported.
(define (r7rs name) (eval name (environment '(scheme base))))
(test #t (eq? vector-map (r7rs 'vector-map)))
(test #t (eq? vector-for-each (r7rs 'vector-for-each)))
(test #t (eq? vector-copy (r7rs 'vector-copy)))
(test #t (eq? vector-copy! (r7rs 'vector-copy!)))
(test #t (eq? vector-fill! (r7rs 'vector-fill!)))
(test #t (eq? vector-append (r7rs 'vector-append)))
(test #t (eq? vector->list (r7rs 'vector->list)))
(test #t (eq? list->vector (r7rs 'list->vector)))
(test #t (eq? vector->string (r7rs 'vector->string)))
(test #t (eq? string->vector (r7rs 'string->vector)))

;; Several vectors, the first the longest: the shortest's length counts (chibi takes the first's).
(test '(2 . 6) (vector-fold (lambda (acc x y) (cons (+ (car acc) 1) (+ (cdr acc) x y))) '(0 . 0)
                            '#(1 2 3) '#(1 2)))
(test '((1 . 10) (2 . 20)) (vector-fold-right (lambda (acc x y) (cons (cons x y) acc)) '()
                                              '#(1 2 3) '#(10 20)))
(test 1 (vector-count < '#(1 5 6 9) '#(2 4)))

;; An empty range at the end: [len, len).
(test '() (reverse-vector->list '#(1 2) 2))
(test '#() (vector-reverse-copy '#(1 2) 2))
(test '#(1 2) (let ((v (vector 1 2))) (vector-reverse! v 2) v))

;; vector-reverse-copy! within one vector, as vector-copy! copies: as if through a temporary.
(test '#(3 2 1) (let ((v (vector 1 2 3))) (vector-reverse-copy! v 0 v) v))
(test '#(1 4 3 2 5) (let ((v (vector 1 2 3 4 5))) (vector-reverse-copy! v 1 v 1 4) v))
(test '#(3 2 3 4 5) (let ((v (vector 1 2 3 4 5))) (vector-reverse-copy! v 0 v 1 3) v))
(test '#(1 2 5 4 3) (let ((v (vector 1 2 3 4 5))) (vector-reverse-copy! v 2 v 2 5) v))
(test '#(1 2 3 2 1) (let ((v (vector 1 2 3 4 5))) (vector-reverse-copy! v 3 v 0 2) v))

;; Errors.
(test-error (vector-swap! (vector 1 2) 0 2))
(test-error (vector-reverse! (vector 1 2 3) 2 1))
(test-error (vector-reverse-copy '#(1 2 3) 0 4))
(test-error (reverse-vector->list '#(1 2 3) 4))
(test-error (vector-index 'not-a-procedure '#(1 2)))
(test-error (vector-fold + 0 '(1 2)))
(test-error (vector-empty? '(1 2)))
(test-error (vector-reverse-copy! (vector 1 2) 1 '#(1 2 3)))

;; A continuation captured inside vector-fold and resumed after it returned: the earlier result
;; stays as it was, and the resumed fold goes on from the captured state.
(test '(6 24)
      (let ((k #f) (results '()))
        (let ((result (vector-fold (lambda (acc x)
                                     (+ acc (if (= x 2) (call/cc (lambda (c) (set! k c) x)) x)))
                                   0 '#(1 2 3))))
          (set! results (cons result results))
          (if (= (length results) 1) (k 20))
          (reverse results))))

;; Long vectors: every loop is a tail call, so none grows the stack.
(define n 200000)
(define long (vector-unfold (lambda (i) i) n))
(test (- n 1) (vector-ref long (- n 1)))
(test (quotient (* n (- n 1)) 2) (vector-fold + 0 long))
(test (- n 1) (vector-fold-right (lambda (acc x) (if (> x acc) x acc)) 0 long))
(test (- n 1) (vector-index (lambda (x) (= x (- n 1))) long))
(test 0 (vector-index-right zero? long))
(test (quotient n 2) (vector-count even? long))
(test #t (vector-every (lambda (x) (< x n)) long))
(test 12345 (vector-binary-search long 12345 -))
(test (- n 1) (vector-ref (vector-reverse-copy long) 0))
(test (- n 1) (car (reverse-vector->list long)))
(test #t (vector= = long (vector-unfold (lambda (i) i) n)))

(test-end)
(test-exit)
