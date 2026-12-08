;; The driver of a chibi-test (tests/srfi-ours/README.md): chibi-scheme's own test of SRFI N,
;; the library (srfi N test), vendored as tests/srfi/<N>/test.sld, which exports run-tests.
;;
;;   chibi-test.scm N
;;
;; The runner puts the file where the library path finds it as (srfi N test), and tests/lib on
;; the library path for the (chibi test) and (chibi) shims; the shim reports each test.
(import (scheme base) (scheme eval) (scheme process-context))

(let ((number (string->number (cadr (command-line)))))
  ((eval 'run-tests (environment (list 'srfi number 'test)))))
