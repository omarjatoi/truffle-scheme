;; SRFI 2, AND-LET*: an AND with local bindings, a guarded LET* special form (design.md D21;
;; docs/srfi.md): the syntax-rules and-let* of the SRFI's repository, 2/and-let.scm, which says
;; what changed. Its name, and-let*, is also SRFI 202's, so it has no (srfi and-let*) alias.
(define-library (srfi 2)
  (import (scheme base))
  (export and-let*)
  (include "2/and-let.scm"))
