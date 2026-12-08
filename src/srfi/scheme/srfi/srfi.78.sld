;; SRFI 78, Lightweight testing (design.md D21; docs/srfi.md): Sebastian Egner's reference
;; implementation, from the SRFI 78 repository's check.scm (commit 234eb26a53a5), under its MIT
;; licence, which 78/check.scm keeps with what changed: check-ec, written with SRFI 42, comes with
;; SRFI 42 (plan.md M15-08). check-report's line is the one the SRFI test runner counts
;; (tests/srfi-ours/README.md, "Counting").
(define-library (srfi 78)
  (import (scheme base)
          (scheme cxr)
          (scheme write))
  (export check check-report check-set-mode! check-reset! check-passed?)
  (include "78/check.scm"))
