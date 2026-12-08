;; SRFI 146's tests of (srfi 146 hash): the repository's library (srfi 146 hash test),
;; tests/srfi/146/srfi/146/hash/test.sld, which no driver runs, as its own tests.scm runs it.
(import (scheme base)
        (srfi 146 hash test))

(run-tests)
