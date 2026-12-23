;; SRFI 153's tests of ours (tests/srfi-ours/README.md), beside the repository's
;; (tests/srfi/153/oset-tests.scm): what it leaves out, the four procedures the sample got wrong
;; (src/srfi/scheme/srfi/153/153-impl.scm), from SRFI 153's text and its example, and a large oset.
(import (scheme base)
        (scheme char)
        (chibi test)
        (srfi 128)
        (srfi 153))

(define number-comparator (make-comparator real? = < number-hash))
(define ci (make-comparator string? string-ci=? string-ci<? string-ci-hash))
(define o (oset number-comparator 3 1 5 2 4))

(test-group "the sample's fixes"
  ;; "Returns the element of oset that is equal ... to element."
  (test "Abc" (oset-member (oset ci "Abc" "x") "aBC" 'none))
  (test 'none (oset-member (oset ci "Abc") "abd" 'none))
  ;; "Returns five values equivalent to the results of invoking (oset-range< oset obj),
  ;; (oset-range<= oset obj), (oset-range= oset obj), (oset-range>= oset obj), and
  ;; (oset-range> oset obj)"
  (test '((1 2) (1 2 3) (3) (3 4 5) (4 5))
        (call-with-values (lambda () (oset-split o 3))
          (lambda osets (map oset->list osets))))
  ;; (oset-catenate comparator oset1 element oset2)
  (test '(1 2 3 4 5 6)
        (oset->list (oset-catenate number-comparator (oset number-comparator 1 2) 3
                                   (oset number-comparator 4 5 6))))
  ;; oset-pop/reverse calls failure on an empty oset, and only then.
  (test 'empty (oset-pop/reverse (oset number-comparator) (lambda () 'empty)))
  (test '((1 2 3 4) 5)
        (call-with-values (lambda () (oset-pop/reverse o)) (lambda (rest x) (list (oset->list rest) x))))
  (test-error (oset-pop/reverse (oset number-comparator))))

(test-group "what the repository's tests leave out"
  ;; SRFI 153's example of oset-accumulate.
  (test '((-3 -2 -1) finished)
        (let-values (((oset s)
                      (oset-accumulate
                       (lambda (terminate i)
                         (if (< i -3)
                             (terminate 'finished)
                             (values i (- i 1))))
                       number-comparator
                       -1)))
          (list (oset->list oset) s)))
  (test '(1 2 3) (oset->list (oset/ordered number-comparator 1 2 3)))
  (test '(1 2 3) (oset->list (list->oset/ordered number-comparator '(1 2 3))))
  (test '(0 1 4 9) (oset->list (oset-unfold (lambda (i) (= i 4)) (lambda (i) (* i i))
                                            (lambda (i) (+ i 1)) 0 number-comparator)))
  (test '(0 2 4) (oset->list (oset-unfold/ordered (lambda (i) (> i 4)) (lambda (i) i)
                                                  (lambda (i) (+ i 2)) 0 number-comparator)))
  (test #t (oset-disjoint? o (oset number-comparator 6 7)))
  (test #f (oset-disjoint? o (oset number-comparator 5 7)))
  (test '("a" "b") (oset->list (oset-adjoin/replace (oset ci "A" "b") "a")))
  (test '("A" "b") (oset->list (oset-adjoin (oset ci "A" "b") "a")))
  (test '(1 2 3 4 5) (oset-fold/reverse cons '() o))
  (test '(5 4 3 2 1) (oset-fold cons '() o))
  (test '(2 4 6 8 10) (oset->list (oset-map/monotone (lambda (x) (* 2 x)) number-comparator o)))
  (test '(0 1 2) (oset->list (oset-map (lambda (x) (quotient x 2)) number-comparator o)))
  (test '(1 2 3 4 5 6) (oset->list (oset-union o (oset number-comparator 6))))
  (test '(1 2) (oset->list (oset-difference o (oset number-comparator 3) (oset number-comparator 4 5))))
  (test '(2 3) (oset->list (oset-intersection o (oset number-comparator 2 3 9) (oset number-comparator 0 2 3))))
  (test '(1 6) (oset->list (oset-xor (oset number-comparator 1 2) (oset number-comparator 2 6))))
  (test #f (oset=? o (oset number-comparator 1 2 3)))
  (test #t (oset>? o (oset number-comparator 1 2 3)))
  (test #f (oset<? o o))
  (test 'none (oset-element-predecessor o 1 (lambda () 'none)))
  (test 2 (oset-element-predecessor o 2.5 (lambda () 'none)))
  (test 3 (oset-element-successor o 2.5 (lambda () 'none)))
  (test '(2 4)
        (let ((seen '()))
          (oset-for-each (lambda (x) (if (even? x) (set! seen (cons x seen)))) o)
          (reverse seen)))
  (test (oset-element-comparator o) number-comparator))

(test-group "a large oset"
  (define n 20000)
  (define big (list->oset number-comparator
                          (let loop ((i 0) (acc '()))
                            (if (= i n) acc (loop (+ i 1) (cons (modulo (* i 7919) n) acc))))))
  (test n (oset-size big))
  (test 0 (oset-min-element big))
  (test (- n 1) (oset-max-element big))
  (test (/ n 2) (oset-count even? big))
  (test (/ n 2) (oset-size (oset-filter odd? big)))
  (test 10 (oset-size (oset-range< (oset-range>= big 100) 110))))
