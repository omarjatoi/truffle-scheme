;; SRFI 26's own test, tests/srfi/26/check.scm, as an R7RS program: upstream wrote it to be loaded
;; after cut.scm at a REPL, and it evaluates each check in (interaction-environment), so this
;; imports (srfi 26) there, imports what the file uses here, and includes it, unedited
;; (tests/srfi/README.md). It errs at the first check that fails, else displays "passed": one
;; test, counted by its end. Its cut and cute come from a program's top level, whose <> and <...>
;; are unbound, as the library's literals are (R7RS 4.3.2).
(import (scheme base) (scheme eval) (scheme repl) (scheme write))
(eval '(import (srfi 26)) (interaction-environment))
(include "check.scm")
