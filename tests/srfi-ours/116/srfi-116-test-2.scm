;; Part 2 of 2 of SRFI 116's own test, tests/srfi/116/srfi-116-test.scm, run unedited in parts
;; (tests/srfi-ours/README.md): compiled at once, the whole test took 68 s on the executors. Each
;; part evaluates the test's forms in the interaction environment, its imports and definitions
;; and its half of the 13 test groups, through tests/lib's (tests parts); SRFI 64 counts its tests.
(import (scheme base) (tests parts))
(run-part "srfi-116-test-2.scm" 2 2 (read-forms "srfi-116-test.scm") test-group-name)
