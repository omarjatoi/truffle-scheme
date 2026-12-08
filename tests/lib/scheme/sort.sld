;; A (scheme sort) shim for the SRFI tests (tests/srfi/, design.md D21 "How the tests run"):
;; R7RS-large's name for SRFI 132, of which SRFI 125's own test (tests/srfi/125/tables-test.sps)
;; imports list-sort. Not a library of the implementation, which has no R7RS-large names (D21,
;; "Scope"): only the tests' library path has it. A stable merge sort in portable R7RS, which
;; merges runs pairwise, a loop per pass.

(define-library (scheme sort)
  (import (scheme base))
  (export list-sort)
  (begin
    (define (merge < a b)
      (let loop ((a a) (b b) (out '()))
        (cond ((null? a) (append (reverse out) b))
              ((null? b) (append (reverse out) a))
              ((< (car b) (car a)) (loop a (cdr b) (cons (car b) out)))
              (else (loop (cdr a) b (cons (car a) out))))))

    (define (merge-pairs < runs)
      (let loop ((runs runs) (out '()))
        (cond ((null? runs) (reverse out))
              ((null? (cdr runs)) (reverse (cons (car runs) out)))
              (else (loop (cddr runs) (cons (merge < (car runs) (cadr runs)) out))))))

    ;; (list-sort < list), SRFI 132's order of arguments.
    (define (list-sort < list)
      (let loop ((runs (map (lambda (x) (cons x '())) list)))
        (cond ((null? runs) '())
              ((null? (cdr runs)) (car runs))
              (else (loop (merge-pairs < runs))))))))
