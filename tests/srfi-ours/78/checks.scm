;; Tests of SRFI 78 (ours: its repository's examples.scm fails four checks on purpose, and uses
;; check-ec, plan.md M15-08). Each procedure and mode first, its output captured; then every result
;; checked by check, which counts them for check-report's line at the end.
(import (scheme base) (scheme char) (scheme write) (srfi 78))

(define (output-of thunk)
  (let ((port (open-output-string)))
    (parameterize ((current-output-port port))
      (thunk))
    (get-output-string port)))

;; The SRFI's examples, in each mode, each from a reset state.
(define (examples)
  (check (+ 1 1) => 2)
  (check (+ 1 1) => 3)
  (check (vector 1) => (vector 1))
  (check (vector 1) (=> eq?) (vector 1)))

(define (in-mode mode)
  (check-reset!)
  (check-set-mode! mode)
  (let* ((printed (output-of examples))
         (report (output-of check-report)))
    (list printed report (check-passed? 2) (check-passed? 4))))

(define report-mode (in-mode 'report))
(define report-failed-mode (in-mode 'report-failed))
(define summary-mode (in-mode 'summary))
(define off-mode (in-mode 'off))

(define all-correct
  (begin (check-reset!)
         (check-set-mode! 'off)
         (check (car '()) => 'not-run)
         (check-set-mode! 'summary)
         (check (* 6 7) => 42)
         (check 'a (=> eq?) 'a)
         (list (check-passed? 2) (check-passed? 1) (check-passed? 3))))

(define unknown-mode
  (guard (e ((error-object? e) (error-object-message e)))
    (check-set-mode! 'loud)
    'no-error))

;; The checks themselves, counted from here; only a failed one is printed.
(check-reset!)
(check-set-mode! 'report-failed)

;; 'report prints each check, its result and whether it is correct, then the report and the
;; first failed example.
(check (car report-mode)
       => (string-append "\n(+ 1 1) => 2 ; correct\n"
                         "\n(+ 1 1) => 2 ; *** failed ***\n ; expected result: 3\n"
                         "\n(vector 1) => #(1) ; correct\n"
                         "\n(vector 1) => #(1) ; *** failed ***\n ; expected result: #(1)\n"))
(check (cadr report-mode)
       => (string-append "\n; *** checks *** : 2 correct, 2 failed. First failed example:\n"
                         "\n(+ 1 1) => 2 ; *** failed ***\n ; expected result: 3\n"))
(check (cddr report-mode) => '(#f #f))

;; 'report-failed prints only the failed checks.
(check (car report-failed-mode)
       => (string-append "\n(+ 1 1) => 2 ; *** failed ***\n ; expected result: 3\n"
                         "\n(vector 1) => #(1) ; *** failed ***\n ; expected result: #(1)\n"))
(check (cadr report-failed-mode) => (cadr report-mode))

;; 'summary prints nothing but the report's line.
(check (car summary-mode) => "")
(check (cadr summary-mode) => "\n; *** checks *** : 2 correct, 2 failed.\n")

;; 'off runs no check, and reports nothing.
(check (car off-mode) => "")
(check (cadr off-mode) => "")
(check (cddr off-mode) => '(#f #f))

;; check-passed? holds when no check failed and as many as its argument were correct; in 'off
;; mode, check doesn't evaluate its expression.
(check all-correct => '(#t #f #f))
(check unknown-mode => "unrecognized mode")

;; check's own forms: => equal?, and (=> equal) with any predicate.
(check (list 1 (vector 2 "three")) => (list 1 (vector 2 "three")))
(check (+ 1 2) (=> =) 3.0)
(check "abc" (=> string-ci=?) "ABC")
(check (string->symbol "x") (=> eq?) 'x)

;; check returns no particular value, and evaluates its expression once.
(define count 0)
(check (begin (set! count (+ count 1)) count) => 1)
(check count => 1)

(check-report)
