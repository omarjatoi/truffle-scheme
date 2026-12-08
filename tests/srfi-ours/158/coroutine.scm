;; SRFI 158's coroutine generators, and what ours changes in the sample (tests/srfi-ours/README.md):
;; a generator whose procedure yields in tail position, or returns without yielding; one called in
;; tail position; generators that nest and interleave; a consumer's continuation captured
;; between two values and re-entered, which resumes the generator where it was then; the
;; closures gtake and make-unfold-generator, which call what they're given as the sample's
;; coroutines do; and gflatten over empty lists. (srfi 221)'s additions are (srfi 158)'s.
(import (scheme base) (srfi 64) (srfi 158) (prefix (srfi 221) srfi-221:))

(test-begin "srfi-158-coroutine")

(define (count-to n)
  (make-coroutine-generator
   (lambda (yield)
     (let loop ((i 0))
       (when (< i n)
         (yield i)
         (loop (+ i 1)))))))

(test-group "yield"
  (define g (make-coroutine-generator (lambda (yield) (yield 'a) (yield 'b))))
  (test-eq 'a (g))
  (test-eq 'b (g))
  (test-assert (eof-object? (g)))
  (test-assert "stays exhausted" (eof-object? (g)))
  (test-equal '() (generator->list (make-coroutine-generator (lambda (yield) 'returned))))
  (test-equal "yield's value" '(#t #t)
    (let* ((results '())
           (g (make-coroutine-generator
               (lambda (yield)
                 (set! results (cons (yield 1) results))
                 (set! results (cons (yield 2) results))))))
      (g) (g) (g)
      (map (lambda (r) (not (eof-object? r))) results))))

(test-group "tail position"
  (define g (count-to 3))
  (define (pull) (g))
  (test-eqv 0 (pull))
  (test-eqv 1 (pull))
  (test-eqv 2 (pull))
  (test-assert (eof-object? (pull)))
  (test-eqv "a loop that calls it in tail position" 4999950000
    (let ((g (count-to 100000)))
      (let loop ((sum 0))
        (let ((v (g)))
          (if (eof-object? v) sum (loop (+ sum v))))))))

(test-group "nesting"
  (define (tree-walk tree)
    (make-coroutine-generator
     (lambda (yield)
       (let walk ((t tree))
         (cond ((null? t) #t)
               ((pair? t) (walk (car t)) (walk (cdr t)))
               (else (yield t)))))))
  (test-equal '(a b c d) (generator->list (tree-walk '((a (b)) (c . d)))))
  (test-equal "interleaved" '((a 1) (b 2) (c 3))
    (generator-map->list list (tree-walk '(a (b c))) (tree-walk '((1 2) 3))))
  (test-equal "a generator inside another's procedure" '(0 10 20)
    (generator->list
     (make-coroutine-generator
      (lambda (yield) (generator-for-each (lambda (x) (yield (* 10 x))) (count-to 3)))))))

(test-group "re-entry"
  ;; The consumer's continuation after the first value, entered again once the generator has gone
  ;; on: the generator, being state, goes on from where it is, not from where it was.
  (test-equal '((0 1 2) (0 3 4))
    (let ((g (count-to 5)) (k #f) (runs '()))
      (let* ((first (call/cc (lambda (c) (set! k c) (g))))
             (more (list (g) (g))))
        (set! runs (cons (cons first more) runs))
        (when (= (length runs) 1)
          (k 0))
        (reverse runs))))
  ;; The producer's continuation before its second yield, entered from the consumer after the
  ;; third value: it yields 1 again, to the call of the generator that came last.
  (test-equal "the producer's continuation entered again" '(0 1 1 2)
    (let* ((again #f)
           (reentered #f)
           (g (make-coroutine-generator
               (lambda (yield)
                 (let loop ((i 0))
                   (when (< i 3)
                     (call/cc (lambda (c) (when (and (= i 1) (not again)) (set! again c))))
                     (yield i)
                     (loop (+ i 1))))))))
      (let* ((a (g)) (b (g)) (c (g)))
        (if reentered
            (list a b c (g))
            (begin (set! reentered #t) (again #f)))))))

(test-group "closures"
  (let ((calls 0))
    (define g (gtake (lambda () (set! calls (+ calls 1)) calls) 3))
    (test-eqv 1 (g))
    (test-eqv "gtake calls its generator once a value" 1 calls)
    (g) (g)
    (test-assert (eof-object? (g)))
    (test-eqv "and not after the last" 3 calls))
  (test-equal '(x y pad) (generator->list (gtake (generator 'x 'y) 3 'pad)))
  (let ((order '()))
    (define (note what v) (set! order (cons what order)) v)
    (define g (make-unfold-generator (lambda (s) (note 'stop? (> s 1))) (lambda (s) (note 'mapper s))
                                     (lambda (s) (note 'successor (+ s 1))) 0))
    (test-eqv 0 (g))
    (test-equal "unfold: nothing called ahead" '(stop? mapper) (reverse order))
    (test-eqv 1 (g))
    (test-assert (eof-object? (g)))
    (test-assert (eof-object? (g)))
    (test-equal '(stop? mapper successor stop? mapper successor stop?) (reverse order))))

(test-group "gflatten"
  (test-equal '(1 2 a) (generator->list (gflatten (generator '() '(1 2) '() '() '(a) '())))))

(test-group "221 in 158"
  (test-eq genumerate srfi-221:genumerate)
  (test-eq generator->stream srfi-221:generator->stream)
  (test-equal '((0 . a) (1 . b)) (generator->list (genumerate (generator 'a 'b))))
  ;; gdelete-duplicates, which 221's own test doesn't call: = is called with the older value first.
  (test-equal '(1 2 3) (generator->list (gdelete-duplicates (generator 1 2 1 3 2 1))))
  (test-equal '(1 5) (let ((calls '()))
                       (generator->list (gdelete-duplicates (generator 1 2 5 3)
                                                            (lambda (a b) (set! calls (cons (list a b) calls))
                                                              (< (abs (- a b)) 3))))))
  (test-equal '((1 2) (1 5) (5 3)) (let ((calls '()))
                       (generator->list (gdelete-duplicates (generator 1 2 5 3)
                                                            (lambda (a b) (set! calls (cons (list a b) calls))
                                                              (< (abs (- a b)) 3))))
                       (reverse calls))))

(test-end "srfi-158-coroutine")
