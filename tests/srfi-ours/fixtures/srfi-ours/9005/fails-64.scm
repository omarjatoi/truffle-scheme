(import (scheme base) (scheme write))
;; What SRFI 64's simple runner prints for a failing test, and at the end.
(display "fails-64.scm:3: FAIL a failing SRFI 64 test\n")
(display "# of expected passes      2\n# of unexpected failures  1\n")
