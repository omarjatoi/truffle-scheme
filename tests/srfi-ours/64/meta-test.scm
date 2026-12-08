;; SRFI 64's own test, tests/srfi/64/srfi-64-test.scm, as an R7RS program: upstream wrote it for a
;; top level that has SRFI 64 loaded (it has no import), so this imports what it uses and includes
;; it, unedited (tests/srfi/README.md). The library path finds the file.
(import (scheme base) (srfi 64))
(include "srfi-64-test.scm")
