(import (scheme base) (srfi 78))
;; A vendored-style SRFI 78 test with one failing check.
(check (+ 1 1) => 2)
(check (* 2 3) => 7)
(check-report)
