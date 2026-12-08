;; Part 1 of a fixture (tests/srfi-ours/README.md): whole.scm run in parts by (tests parts).
(import (scheme base) (scheme eval) (scheme repl) (tests parts))
(eval '(import (chibi test)) (interaction-environment))
(run-part "part-1.scm" '(("a") ("b")) 1 (read-forms "whole.scm") test-group-name)
