;; SRFI 117's own test, tests/srfi/117/list-queues/list-queues-test.scm, as an R7RS program:
;; upstream wrote it for chibi and CHICKEN, whose clauses of its cond-expand import what it uses,
;; so this imports that and includes it, unedited (tests/srfi/README.md). The library path finds
;; the file.
(import (scheme base) (chibi test) (srfi 117))
(include "list-queues/list-queues-test.scm")
