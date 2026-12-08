(define-library (srfi 9001 test)
  (export run-tests)
  (import (chibi) (chibi test))
  (begin
    (define (run-tests)
      (test-begin "fixture 9001's chibi-test")
      (test 2 (+ 1 1))
      (test-error (car '()))
      (test-end))))
