;; SRFI 146's tests of ours (tests/srfi-ours/README.md), of (srfi 146), beside the repository's:
;; a large mapping (the red-black tree's depth), a comparator of the program's, proper inclusion,
;; and continuations captured in the procedures a mapping calls, resumed after the call returned:
;; mappings are persistent, so each resumption sees the one it was captured in.
(import (scheme base)
        (scheme char)
        (chibi test)
        (srfi 128)
        (srfi 146))

(define number-comparator (make-comparator real? = < number-hash))

(define (iota-list n)
  (let loop ((i (- n 1)) (acc '()))
    (if (< i 0) acc (loop (- i 1) (cons i acc)))))

(test-group "large mappings"
  (define n 20000)
  (define m
    (let loop ((i 0) (m (mapping number-comparator)))
      (if (= i n) m (loop (+ i 1) (mapping-set m (modulo (* i 7919) n) i)))))
  (test n (mapping-size m))
  (test 0 (mapping-min-key m))
  (test (- n 1) (mapping-max-key m))
  (test (/ (* n (- n 1)) 2) (mapping-fold (lambda (k v acc) (+ k acc)) 0 m))
  (test (iota-list n) (mapping-keys m))
  (test 4999 (mapping-key-predecessor m 5000 (lambda () #f)))
  (test 5001 (mapping-key-successor m 5000 (lambda () #f)))
  (let ((evens (mapping-filter (lambda (k v) (even? k)) m)))
    (test (/ n 2) (mapping-size evens))
    (test #f (mapping-contains? evens 4999))
    (test (/ n 2) (mapping-size (mapping-delete-all m (mapping-keys evens)))))
  (let-values (((lt le eq ge gt) (mapping-split m 10000)))
    (test '(10000 10001 1 10000 9999)
          (map mapping-size (list lt le eq ge gt)))
    (test n (mapping-size (mapping-catenate number-comparator lt 10000 'pivot gt)))
    (test 'pivot (mapping-ref (mapping-catenate number-comparator lt 10000 'pivot gt) 10000)))
  (test 100 (mapping-size (mapping-range< (mapping-range>= m 9000) 9100))))

(test-group "a mapping over a comparator of the program's"
  (define ci (make-comparator string? string-ci=? string-ci<? string-ci-hash))
  (define m (mapping ci "b" 2 "A" 1 "C" 3))
  (test '("A" "b" "C") (mapping-keys m))
  (test 2 (mapping-ref m "B"))
  (test 10 (mapping-ref (mapping-set m "a" 10) "A"))
  (test '("A" "b" "C") (mapping-keys (mapping-adjoin m "a" 10)))
  (test 1 (mapping-ref (mapping-adjoin m "a" 10) "A")))


(test-group "proper inclusion"
  ;; SRFI 146: mapping<? "Returns #t if each mapping other than the last is a proper subset of
  ;; the following mapping"; the sample's held of two disjoint mappings.
  (define c (make-default-comparator))
  (define a (mapping number-comparator 1 'a))
  (define b (mapping number-comparator 2 'b))
  (define ab (mapping number-comparator 1 'a 2 'b))
  (test #f (mapping<? c a b))
  (test #f (mapping>? c a b))
  (test #t (mapping<? c a ab))
  (test #f (mapping<? c ab ab))
  (test #t (mapping>? c ab b))
  (test #f (mapping>? c b ab))
  (test #f (mapping<=? c a b))
  (test #f (mapping>=? c a b))
  (test #t (mapping>=? c ab a a)))

(test-group "continuations captured in a fold, resumed after it returned"
  (define m (mapping number-comparator 1 'a 2 'b 3 'c 4 'd))
  (define (resumed fold structure)
    ;; Capture at the first key the fold visits, let the fold finish, then resume there twice
    ;; with another accumulator: each run folds the rest of the same structure.
    (let ((k #f) (runs '()))
      (let ((result (fold (lambda (key value acc)
                            (if (null? acc)
                                (call/cc (lambda (c) (set! k c) (cons key acc)))
                                (cons key acc)))
                          '()
                          structure)))
        (set! runs (cons (length result) runs))
        (if (< (length runs) 3)
            (k (list 'x 'y 'z))
            (reverse runs)))))
  (test '(4 6 6) (resumed mapping-fold m))
  (test '(1 2 3 4) (mapping-keys m)))

(test-group "continuations captured in an update, resumed twice"
  (define m (mapping number-comparator 1 10 2 20 3 30))
  (define (resumed update ref structure)
    (let ((k #f) (results '()))
      (let ((new (update structure 2
                         (lambda (value)
                           (call/cc (lambda (c) (set! k c) (+ value 1)))))))
        (set! results (cons (ref new 2) results))
        (if (< (length results) 3)
            (k (* 100 (length results)))
            (list (reverse results) (ref structure 2))))))
  (test '((21 100 200) 20) (resumed mapping-update mapping-ref m))
  (test '(10 20 30) (mapping-values m)))
