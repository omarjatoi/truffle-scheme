;; SRFI 133's own test, tests/srfi/133/vectors/vectors-test.scm, as an R7RS program: upstream wrote
;; it for chibi, CHICKEN, Guile and Gambit, whose clauses of its cond-expand import what it uses,
;; so this imports that and includes it, unedited (tests/srfi/README.md). The library path finds
;; the file.
(import (scheme base) (chibi test) (srfi 133))
(include "vectors/vectors-test.scm")
