;; SRFI 264's own test, tests/srfi/264/srfi-264-test.scm, run unedited (tests/srfi/README.md) in
;; parts: srfi-264-test-<k>.scm includes this and calls (run-test-part k), and tests.tsv's parts
;; row runs the parts, each in a fresh context, in place of the file (tests/srfi-ours/README.md,
;; "Vendored, with a file too long to run whole"). Compiled at once, the whole test takes longer
;; than ConformanceRunner gives a file.
;;
;; - A part reads the file as data and evaluates, through (tests parts), its forms in the
;;   interaction environment, in order: the import, the definitions, the ssre-definitions calls
;;   (which bind the names the first tests use, and restore the defaults half way), test-begin
;;   and test-end, and its share of the tests.
;; - A unit is one test, a test-ssre or test-sre form, named by its index, as many tests are in
;;   the file twice: (begin 'i form), which evaluates as the form does. The parts are runs of
;;   consecutive units.
;; - SRFI 64 prints each part's summary, which counts its tests.

(define test-file "srfi-264-test.scm")

(define parts 10)

(define (headed? form name) (and (pair? form) (eq? (car form) name)))

(define (test? form) (or (headed? form 'test-ssre) (headed? form 'test-sre)))

(define (unit-forms)
  (let loop ((forms (read-forms test-file)) (i 0) (acc '()))
    (cond ((null? forms) (reverse acc))
          ((test? (car forms)) (loop (cdr forms) (+ i 1) (cons `(begin ',i ,(car forms)) acc)))
          (else (loop (cdr forms) i (cons (car forms) acc))))))

(define (unit-name form)
  (and (headed? form 'begin) (pair? (cdr form)) (headed? (cadr form) 'quote) (cadr (cadr form))))

(define (run-test-part k)
  (run-part (string-append "srfi-264-test-" (number->string k) ".scm") parts k (unit-forms)
            unit-name))
