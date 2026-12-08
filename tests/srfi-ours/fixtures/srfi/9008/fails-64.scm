(import (scheme base) (srfi 64))
;; A vendored-style SRFI 64 test with one failing test-assert, in the second of two outermost
;; groups, each reporting its own summary.
(test-begin "first group")
(test-assert "passes" #t)
(test-end "first group")
(test-begin "second group")
(test-assert "a failing test-assert" #f)
(test-equal "also passes" 2 (+ 1 1))
(test-end "second group")
