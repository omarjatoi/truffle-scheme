;; SRFI 132, Sort Libraries (design.md D21; docs/srfi.md): the sample implementation, from the
;; SRFI 132 repository's sorting/ (commit 3e94af40ac38): Olin Shivers's sort package, under his
;; notices, and the repository's select.scm, which has none, under the SRFI's licence (the
;; Copyright section of srfi-132.html). The files in 132/ are upstream's but for lmsort.scm, whose
;; list merges loop, vmsort.scm, whose merge sort no longer takes quadratic time on a vector with
;; no runs, and sort.scm, whose list-sort is the merge sort; each says what changed. The
;; exports and imports are the repository's 132.sld's (srfi 132 sorting), without its cond-expand
;; for R6RS's (rnrs sorting), and with assert and random-integer defined here (the sample imports
;; random-integer from (srfi 27) only to choose select.scm's pivots), and call-with-values, below.
;;
;; Everything that calls the comparison is Scheme (rule 1), so the JIT inlines it into the sorts.
(define-library (srfi 132)
  (export list-sorted?               vector-sorted?
          list-sort                  vector-sort
          list-stable-sort           vector-stable-sort
          list-sort!                 vector-sort!
          list-stable-sort!          vector-stable-sort!
          list-merge                 vector-merge
          list-merge!                vector-merge!
          list-delete-neighbor-dups  vector-delete-neighbor-dups
          list-delete-neighbor-dups! vector-delete-neighbor-dups!
          vector-find-median         vector-find-median!
          vector-select!             vector-separate!)
  (import (except (scheme base) vector-copy vector-copy! call-with-values)
          (rename (only (scheme base) call-with-values vector-copy vector-copy! vector-fill!)
                  (call-with-values r7rs-call-with-values)
                  (vector-copy  r7rs-vector-copy)
                  (vector-copy! r7rs-vector-copy!)
                  (vector-fill! r7rs-vector-fill!))
          (scheme cxr))
  (begin
    ;; Each vector procedure parses its optional start and end as
    ;;   (call-with-values (lambda () (vector-start+end v rest)) (lambda (start end) body ...)),
    ;; with the whole procedure in the consumer. Here that is a let of the two: every such
    ;; consumer passed through the prelude's one call-with-values, which code compiled at once
    ;; recompiled with each in turn inlined, and the test's checks of the sorts compiled for
    ;; longer than its runner allows a file on the executors (tests/srfi-ours/132). Any other
    ;; call-with-values is R7RS's.
    (define-syntax call-with-values
      (syntax-rules (lambda vector-start+end)
        ((_ (lambda () (vector-start+end v rest)) (lambda (start end) body ...))
         (let ((start (vector-start v rest)) (end (vector-end v rest))) body ...))
        ((_ producer consumer) (r7rs-call-with-values producer consumer))))
    ;; vector-start+end's two values (132/vector-util.scm).
    (define (vector-start v rest) (if (pair? rest) (car rest) 0))
    (define (vector-end v rest) (if (and (pair? rest) (pair? (cdr rest))) (cadr rest) (vector-length v)))

    (define (assert x)
      (if (not x)
          (error "assertion failure")))

    ;; A pivot index in [0, n) for select.scm's quickselect, from a linear congruential
    ;; generator (glibc's constants) scaled by its high bits: any spread of indices does, and
    ;; none needs (srfi 27)'s state, whose default source the user's program may be drawing from.
    (define random-state 12345)
    (define (random-integer n)
      (set! random-state (modulo (+ (* random-state 1103515245) 12345) 2147483648))
      (quotient (* random-state n) 2147483648)))
  (include "132/delndups.scm"
           "132/lmsort.scm"
           "132/sortp.scm"
           "132/vector-util.scm"
           "132/vhsort.scm"
           "132/visort.scm"
           "132/vmsort.scm"
           "132/vqsort2.scm"
           "132/vqsort3.scm"
           "132/sort.scm"
           "132/select.scm"))
