;; SRFI 232's own tests, tests/srfi/232/test-body.scm, against (srfi 232): upstream's programs
;; (test-srfi-64.scm, test-chibi.scm) include the sample, srfi-232.scm, before it, so they would
;; test their own copy. This imports (srfi 232) and SRFI 64, whose test-eqv and test-equal the
;; file uses, and includes it, unedited (tests/srfi/README.md): 17 tests. Then the document's
;; examples, define-curried among them, which the file doesn't use: 8 more.
(import (scheme base) (srfi 1) (srfi 64) (srfi 232))

(include "test-body.scm")

(test-group "The document's examples"
  (define-curried (add* x y) (+ x y))
  (test-equal '(3 4 5) (map (add* 2) '(1 2 3)))
  (test-eqv 7 (add* 3 4))
  (define-curried (fold* proc base lis)
    (fold proc base lis))
  (test-equal '(15 120)
              (let ((sum (fold* + 0))
                    (product (fold* * 1))
                    (lis '(1 2 3 4 5)))
                (list (sum lis) (product lis))))
  (define foo (curried (a b . rest) (list a b rest)))
  (test-equal '(1 2 (3 4)) ((foo 1) 2 3 4))
  (test-equal '(a b ()) ((foo 'a) 'b))
  (test-eqv 6 ((curried (a)
                 (curried (b)
                   (curried (c) (+ a b c)))) 1 2 3))
  (test-eqv 5 ((curried () (curried (x y) (+ x y))) 2 3))
  (test-equal '(4 30) (((curried (x)
                          (curried ()
                            (curried (y z)
                              (list x (* y z))))) 4 5) 6)))
