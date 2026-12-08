;; A stand-in for (srfi 126) in the SRFI tests (tests/srfi/, design.md D21 "How the tests run"),
;; until M15-23 adds SRFI 126: SRFI 125's own test (tests/srfi/125/tables-test.sps) imports its
;; hashtable-copy, on a SRFI 125 table. Only the tests' library path has it, and the SRFI
;; project's libraries come before the library path (D21, "Where they live"), so M15-23's (srfi
;; 126) takes its place, and M15-23 deletes it.

(define-library (srfi 126)
  (import (scheme base) (only (srfi 125) hash-table-copy))
  (export hashtable-copy)
  (begin
    (define (hashtable-copy table . mutable)
      (apply hash-table-copy table mutable))))
