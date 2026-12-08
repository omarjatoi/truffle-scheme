;; chibi-scheme's test of SRFI 1, tests/srfi/1/test.sld, run unedited (tests/srfi/README.md) in
;; parts: test-<k>.scm includes this and calls (run-part-of-test k), and tests.tsv's parts row runs
;; the parts, each in a fresh context, in place of the file (tests/srfi-ours/README.md).
;;
;; - The file is the library (srfi 1 test), whose run-tests is one body of 161 tests. Compiled at
;;   once, the file took most of a minute on the executors, and once ran over ConformanceRunner's
;;   120 s there; interpreted, about a second. The time is Graal compiling what the tests call,
;;   which a part compiles only for its share. A part reads the library as data, imports its
;;   imports into the interaction environment and evaluates its share of the body's forms there,
;;   each a top-level form, through tests/lib's (tests parts).
;; - A unit is a form of the body; test-begin and test-end, which every part runs, aren't. The
;;   parts are `parts` consecutive runs of units, so they run each test once, in the file's order.
;;   The last quarter's tests compile longest: in two parts, the second took 34 s here.
;; - The (chibi test) shim reports each test, which counts a part's tests.

(define test-file "test.sld")

(define parts 4)

(define (run-part-of-test k)
  (let* ((library (car (read-forms test-file)))
         (declarations (cddr library))
         (run-tests (cadr (assq 'begin declarations)))
         ;; Each form of run-tests's body numbered, so (tests parts) can name it: (i form), with #f
         ;; for test-begin and test-end.
         (numbered (let loop ((forms (cddr run-tests)) (i 1) (acc '()))
                     (if (null? forms)
                         (reverse acc)
                         (let ((form (car forms)))
                           (if (and (pair? form) (memq (car form) '(test-begin test-end)))
                               (loop (cdr forms) i (cons (list #f form) acc))
                               (loop (cdr forms) (+ i 1) (cons (list i form) acc))))))))
    (eval (assq 'import declarations) (interaction-environment))
    (for-each (lambda (numbered-form) (eval (cadr numbered-form) (interaction-environment)))
              (part-forms (string-append "test-" (number->string k) ".scm") parts k numbered car))))
