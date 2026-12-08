#!/usr/bin/env scheme
;; plan.md M15-04, design.md D17 "Scripts": a program whose first line starts with #!/
;; skips that line, as chibi-scheme does.
(import (scheme base) (scheme write))

(display "a script's first line is skipped")
(newline)
