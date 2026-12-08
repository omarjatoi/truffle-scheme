(import (scheme base) (srfi 64))
;; SRFI 64 itself, two outermost groups: each installs a runner that reports its own summary, and
;; the runner sums them.
(test-begin "one")
(test-assert "first" #t)
(test-end "one")
(test-group "two"
  (test-equal "second" 4 (* 2 2))
  (test-expect-fail 1)
  (test-assert "third, failing as expected" #f))
