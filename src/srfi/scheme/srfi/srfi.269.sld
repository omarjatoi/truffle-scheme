;; SRFI 269, Portable Test Definitions (design.md D21; docs/srfi.md): ours, written from the SRFI's
;; document. Its sample implementation (guile-ares-rs's src/srfi-269) is under the GPL, so none of
;; it is used. The definitions are in 269/definitions.scm; the default test runner, which runs
;; tests by SRFI 64 so that its summary counts them, in 269/runner.scm.
(define-library (srfi 269)
  (import (scheme base)
          (scheme case-lambda)
          (scheme write)
          (srfi 64))
  (export is testing metadata
          test test-loader suite suite-loader define-suite
          current-test-runner set-default-test-runner!
          test? suite? suite-loader?)
  (include "269/definitions.scm"
           "269/runner.scm"))
