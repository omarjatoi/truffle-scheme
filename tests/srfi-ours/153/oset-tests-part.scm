;; SRFI 153's own test, tests/srfi/153/oset-tests.scm, run unedited (tests/srfi/README.md) in
;; parts: oset-tests-<k>.scm includes this and calls (run-part k), and tests.tsv runs the parts,
;; each in a fresh context.
;;
;; The file is imports, definitions of comparators and osets, and one test-group, "osets", of
;; eleven. A part reads its forms as data and evaluates them in the interaction environment, where
;; import is a form like the others: all but the outer group, then that group with its share of the
;; inner ones, which parts names, through tests/lib's (tests parts), so the parts run each group
;; once. No group uses what another one sets. Compiled at once, the whole test compiles for longer
;; on the executors than ConformanceRunner gives a file.

(define test-file "oset-tests.scm")

(define parts
  '(("oset/constructors" "osets/predicates" "osets/accessors")
    ("osets/updaters")
    ("oset/whole" "osets/mapping")
    ("osets/conversions" "osets/subsets" "osets/setops")
    ("osets/single" "osets/divide")))

(define (run-part k)
  (let* ((env (interaction-environment))
         (forms (reverse (read-forms test-file)))
         (outer (car forms))
         (groups (part-forms (string-append "oset-tests-" (number->string k) ".scm")
                             parts k (cddr outer) test-group-name)))
    (for-each (lambda (form) (eval form env)) (reverse (cdr forms)))
    (eval `(,(car outer) ,(cadr outer) ,@groups) env)))
