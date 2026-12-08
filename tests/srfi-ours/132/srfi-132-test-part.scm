;; SRFI 132's own test, tests/srfi/132/sorting/srfi-132-test.sps, run unedited (tests/srfi/README.md)
;; in parts: srfi-132-test-<k>.scm includes this and calls (run-part k), and tests.tsv's parts row
;; runs the parts, each in a fresh context, in place of the file.
;;
;; - The test is a Larceny program: two define-library forms, (local olin), which includes the
;;   vendored files of the sample for Olin Shivers's own sorts, and (local benchmarking), then the
;;   program's import and body. That is no R7RS program, so a part reads its forms as data and
;;   evaluates them in the interaction environment, where define-library and import are forms like
;;   the others, as Larceny's top level takes them. A library's includes are named from the
;;   working directory, sorting/, where the test's own directory has them.
;; - Each part evaluates the libraries, the import and every definition, and its share of the
;;   body's other forms, the checks, which `parts` below gives as runs of checks, numbered from 1;
;;   tests/lib's (tests parts) refuses to run a part unless the runs name each check once. Compiled
;;   at once, the whole test compiles for minutes on the executors, more than ConformanceRunner
;;   gives a file; in parts, each compiles what its checks call. Olin's two test suites, the first
;;   two checks, and test-all-sorts, which calls every sort, compile longest, so each is a part of
;;   its own (in three runs of consecutive checks, the first part took 105 s on the executors).
;; - The test imports (scheme base) without its vector-copy, which Olin's code then calls, but
;;   never defines it: the interaction environment's is R7RS's, which does what that code means.
;; - A failing check prints "Error: test failed: <name>" and goes on, and the program ends
;;   normally either way, so a part captures the output, prints it, and fails if a check did.

(define test-file "sorting/srfi-132-test.sps")

;; Each part's checks, as runs (first last): (stable-sort), (unstable-sort), the checks written for
;; SRFI 132 in two halves, and test-all-sorts with the benchmarks, which don't run, and the end.
(define parts '(((1 1)) ((2 2)) ((3 126)) ((127 250)) ((251 256))))

(define (numbers from to)
  (if (> from to) '() (cons from (numbers (+ from 1) to))))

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

(define (run-part k)
  (let* ((env (interaction-environment))
         (forms (read-forms test-file))
         ;; Each form numbered, (i form), with #f for the declarations, which every part runs.
         (numbered (let loop ((forms forms) (i 1) (acc '()))
                     (cond ((null? forms) (reverse acc))
                           ((declaration? (car forms)) (loop (cdr forms) i (cons (list #f (car forms)) acc)))
                           (else (loop (cdr forms) (+ i 1) (cons (list i (car forms)) acc))))))
         (table (map (lambda (runs) (apply append (map (lambda (run) (apply numbers run)) runs))) parts))
         (output (open-output-string)))
    (parameterize ((current-output-port output))
      (for-each (lambda (form) (eval (from-workdir (cadr form)) env))
                (part-forms (string-append "srfi-132-test-" (number->string k) ".scm") table k numbered car)))
    (let ((text (get-output-string output)))
      (write-string text)
      (exit (not (contains? text "Error: test failed"))))))
