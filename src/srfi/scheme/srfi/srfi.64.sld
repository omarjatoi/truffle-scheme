;;; SPDX-FileCopyrightText: 2015 Taylan Kammer <taylan.kammer@gmail.com>
;;;
;;; SPDX-License-Identifier: MIT

;; SRFI 64, A Scheme API for test suites (design.md D21; docs/srfi.md): Taylan Kammer's
;; implementation, from the SRFI 64 repository's contrib/taylan.kammer (commit 2d6a9fc51405),
;; under the SRFI's MIT licence; each file in 64/ keeps its notice and says what changed.
;;
;; Changed for truffle-scheme: upstream's four libraries, (srfi 64 test-runner), (srfi 64
;; source-info), (srfi 64 test-runner-simple) and (srfi 64 execution), are one, as the SRFI names
;; no sublibraries (D21), with 64.sld's exports; it imports R7RS-small alone, where upstream also
;; imports SRFI 1, 35 and 48 and syntax-case (each file says what replaces them).
(define-library (srfi 64)
  (import (scheme base)
          (scheme case-lambda)
          (scheme complex)
          (scheme eval)
          (scheme process-context)
          (scheme read)
          (scheme repl)
          (scheme write))
  (export
   ;; Execution
   test-begin test-end test-group test-group-with-cleanup

   test-skip test-expect-fail
   test-match-name test-match-nth
   test-match-all test-match-any

   test-assert test-eqv test-eq test-equal test-approximate
   test-error test-read-eval-string

   test-apply test-with-runner

   test-exit

   ;; Test runner
   test-runner-null test-runner? test-runner-reset

   test-result-alist test-result-alist!
   test-result-ref test-result-set!
   test-result-remove test-result-clear

   test-runner-pass-count
   test-runner-fail-count
   test-runner-xpass-count
   test-runner-xfail-count
   test-runner-skip-count

   test-runner-test-name

   test-runner-group-path
   test-runner-group-stack

   test-runner-aux-value test-runner-aux-value!

   test-result-kind test-passed?

   test-runner-on-test-begin test-runner-on-test-begin!
   test-runner-on-test-end test-runner-on-test-end!
   test-runner-on-group-begin test-runner-on-group-begin!
   test-runner-on-group-end test-runner-on-group-end!
   test-runner-on-final test-runner-on-final!
   test-runner-on-bad-count test-runner-on-bad-count!
   test-runner-on-bad-end-name test-runner-on-bad-end-name!

   test-runner-factory test-runner-create
   test-runner-current test-runner-get

   ;; Simple test runner
   test-runner-simple
   test-on-group-begin-simple test-on-group-end-simple test-on-final-simple
   test-on-test-begin-simple test-on-test-end-simple
   test-on-bad-count-simple test-on-bad-end-name-simple)
  (include "64/test-runner.scm"
           "64/source-info.scm"
           "64/test-runner-simple.scm"
           "64/execution.scm"))
