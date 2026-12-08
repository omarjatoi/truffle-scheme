;; SRFI 132's own test, tests/srfi/132/sorting/srfi-132-test.sps, run unedited (tests/srfi/README.md)
;; in parts: srfi-132-test-<k>.scm includes this and calls (run-part k n), and tests.tsv runs the
;; n parts, each in a fresh context.
;;
;; - The test is a Larceny program: two define-library forms, (local olin), which includes the
;;   vendored files of the sample for Olin Shivers's own sorts, and (local benchmarking), then the
;;   program's import and body. That is no R7RS program, so a part reads its forms as data and
;;   evaluates them in the interaction environment, where define-library and import are forms like
;;   the others, as Larceny's top level takes them. A library's includes are named from the
;;   working directory, sorting/, where the test's own directory has them.
;; - Each part evaluates the libraries, the import and every definition, and its share of the
;;   body's other forms, the checks: part k of n the k-th of n runs of consecutive checks, so the
;;   n parts run each check once. Compiled at once, the whole test compiles for minutes on the
;;   executors, more than ConformanceRunner gives a file; in parts, each compiles what its checks
;;   call.
;; - The test imports random-integer from (srfi 27), only to fill its random vectors. Until (srfi
;;   27) is a library (plan.md M15-35), a part declares a stand-in first: a linear congruential
;;   generator, which serves the test as well. With (srfi 27), the real one runs.
;; - The test imports (scheme base) without its vector-copy, which Olin's code then calls, but
;;   never defines it: the interaction environment's is R7RS's, which does what that code means.
;; - A failing check prints "Error: test failed: <name>" and goes on, and the program ends
;;   normally either way, so a part captures the output, prints it, and fails if a check did.

(define test-file "sorting/srfi-132-test.sps")

(define (read-forms file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (if (eof-object? form)
              (reverse forms)
              (loop (cons form forms))))))))

(define (head form) (and (pair? form) (car form)))

;; The library and import forms, and the definitions: define and the test's define-test-suite and
;; define-test-case among them.
(define (declaration? form)
  (and (symbol? (head form))
       (or (eq? (head form) 'import)
           (let ((name (symbol->string (head form))))
             (and (>= (string-length name) 6) (string=? (substring name 0 6) "define"))))))

;; A define-library form with each (include "file" ...) named from the working directory.
(define (from-workdir form)
  (if (eq? (head form) 'define-library)
      (map (lambda (decl)
             (if (eq? (head decl) 'include)
                 (cons 'include (map (lambda (name) (string-append "sorting/" name)) (cdr decl)))
                 decl))
           form)
      form))

(define (contains? text part)
  (let ((n (string-length text)) (m (string-length part)))
    (let loop ((i 0))
      (and (<= (+ i m) n)
           (or (string=? (substring text i (+ i m)) part)
               (loop (+ i 1)))))))

(define (run-part k n)
  (let* ((env (interaction-environment))
         (forms (read-forms test-file))
         (checks (let loop ((forms forms) (count 0))
                   (cond ((null? forms) count)
                         ((declaration? (car forms)) (loop (cdr forms) count))
                         (else (loop (cdr forms) (+ count 1))))))
         (from (quotient (* (- k 1) checks) n))
         (to (quotient (* k checks) n))
         (output (open-output-string)))
    (cond-expand
     ((library (srfi 27)))
     (else
      (eval '(define-library (srfi 27)
               (export random-integer)
               (import (scheme base))
               (begin
                 (define state 4242)
                 (define (random-integer n)
                   (set! state (modulo (+ (* state 1103515245) 12345) 2147483648))
                   (quotient (* state n) 2147483648))))
            env)))
    (parameterize ((current-output-port output))
      (let loop ((forms forms) (i 0))
        (if (pair? forms)
            (let ((form (car forms)))
              (cond ((declaration? form)
                     (eval (from-workdir form) env)
                     (loop (cdr forms) i))
                    (else
                     (if (and (<= from i) (< i to))
                         (eval form env))
                     (loop (cdr forms) (+ i 1))))))))
    (let ((text (get-output-string output)))
      (write-string text)
      (exit (not (contains? text "Error: test failed"))))))
