;; SRFI 189's own tests, vendored (tests/srfi/189/), as its repository runs them with SRFI 78:
;; test-srfi-78.scm imports (srfi 78) for check, then includes test-body.scm and test-syntax.scm.
;; None of the three is an R7RS program (vendored.tsv: included): they are top-level code, as
;; test-body.scm shows, importing in forms of its own and loading test-syntax.scm, with load, into
;; the interaction environment, where its tests need the check test-srfi-78.scm imports. So this
;; program loads test-srfi-78.scm into the interaction environment, where import is a form like
;; the others, as a REPL would. Its check-report counts the 304 checks.
(import (scheme base) (scheme load) (scheme repl))
(load "test-srfi-78.scm" (interaction-environment))
