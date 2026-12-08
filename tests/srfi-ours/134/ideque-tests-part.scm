;; SRFI 134's own test, tests/srfi/134/srfi-134-tests.scm, run unedited (tests/srfi/README.md) in
;; parts: ideque-tests-<k>.scm includes this and calls (run-part k), and tests.tsv runs the
;; parts, each in a fresh context.
;;
;; - Upstream wrote the test for CHICKEN and a "generic R7RS implementation with SRFI 64": a
;;   cond-expand whose else clause imports (srfi 1), (srfi 64), (srfi 134) and (srfi 158), then
;;   one test-group of nine. A part reads the forms as data and evaluates them in the interaction
;;   environment, where import is a form like the others: the cond-expand, then the outer
;;   test-group with its share of the inner ones, which parts names, through tests/lib's
;;   (tests parts), so the parts run each group once. Compiled at once, the whole test compiles
;;   for longer on the executors than ConformanceRunner gives a file; in parts, each compiles what
;;   its groups call, under a minute: searching, alone, takes the longest.
;; - The else clause's checks are CHICKEN's test egg's, though: (test expected expr), which SRFI 64
;;   spells test-equal, defined here so. The test also uses what CHICKEN and chibi have without an
;;   import: R7RS's char-ci=?, which the interaction environment has, and SRFI 8's receive,
;;   defined here as SRFI 8 does until (srfi 8) is a library (plan.md M15-13).
;; - SRFI 64 prints each part's summary, which counts its tests.

(define test-file "srfi-134-tests.scm")

(define parts
  '(("ideque/constructors" "ideque/predicates")
    ("ideque/queue-operations" "ideque/other-accessors")
    ("ideque/whole-ideque" "ideque/mapping")
    ("ideque/filtering")
    ("ideque/searching")))

(define (run-part k)
  (let* ((env (interaction-environment))
         (forms (read-forms test-file))
         (outer (cadr forms))
         (groups (part-forms (string-append "ideque-tests-" (number->string k) ".scm")
                             parts k (cddr outer) test-group-name)))
    (eval (car forms) env)
    (eval '(define-syntax test
             (syntax-rules ()
               ((_ expected expr) (test-equal expected expr))
               ((_ name expected expr) (test-equal name expected expr))))
          env)
    (eval '(define-syntax receive
             (syntax-rules ()
               ((_ formals expression body ...)
                (call-with-values (lambda () expression) (lambda formals body ...)))))
          env)
    (eval `(,(car outer) ,(cadr outer) ,@groups) env)))
