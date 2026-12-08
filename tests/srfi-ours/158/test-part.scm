;; chibi-scheme's test of SRFI 158, tests/srfi/158/test.sld, run unedited (tests/srfi/README.md) in
;; parts: test-<k>.scm includes this and calls (run-part-of-test k), and tests.tsv's parts row runs
;; the parts, each in a fresh context, in place of the file (tests/srfi-ours/README.md).
;;
;; - The file is the library (srfi 158 test): definitions, then run-tests, whose body is two test
;;   groups, "srfi-158: generators" of three groups and "srfi-158: accumulators". Compiled at
;;   once, it took 82 s on the executors. A part reads the library as data, imports its imports
;;   into the interaction environment, evaluates its definitions there, and then each outer group
;;   with its share of the units, through tests/lib's (tests parts).
;; - A unit is an inner group of an outer group that has them, else an outer group whole; the
;;   parts table names each unit once, so the parts run each test once, under the same groups.
;; - The (chibi test) shim reports each test, which counts a part's tests.

(define test-file "test.sld")

(define parts
  '(("generators/constructors")
    ("generators/operators")
    ("generators/consumers" "srfi-158: accumulators")))

(define (group? form)
  (and (pair? form) (eq? (car form) 'test-group)))

(define (run-part-of-test k)
  (let* ((env (interaction-environment))
         (library (car (read-forms test-file)))
         (declarations (cddr library))
         (body (cdr (assq 'begin declarations)))
         (run-tests? (lambda (form) (and (pair? form) (eq? (car form) 'define)
                                         (pair? (cadr form)) (eq? (caadr form) 'run-tests))))
         (run-tests (let loop ((forms body))
                      (if (run-tests? (car forms)) (car forms) (loop (cdr forms)))))
         ;; Each outer group's forms as units: (unit-name outer-name form), unit-name #f for a
         ;; form every part runs.
         (units (apply append
                       (map (lambda (outer)
                              (let ((name (cadr outer)) (forms (cddr outer)))
                                (if (null? (filter group? forms))
                                    (list (list name name outer))
                                    (map (lambda (form) (list (and (group? form) (cadr form)) name form))
                                         forms))))
                            (filter group? (cddr run-tests)))))
         (mine (part-forms (string-append "test-" (number->string k) ".scm") parts k units car)))
    (eval (assq 'import declarations) env)
    (for-each (lambda (form) (if (not (run-tests? form)) (eval form env))) body)
    ;; Each outer group again, with the part's forms of it, in order.
    (for-each (lambda (outer)
                (let ((forms (map caddr (filter (lambda (unit) (equal? (cadr unit) (cadr outer))) mine))))
                  (cond ((null? forms))
                        ((and (= 1 (length forms)) (eq? (car forms) outer)) (eval outer env))
                        ((null? (filter group? forms)))
                        (else (eval `(test-group ,(cadr outer) ,@forms) env)))))
              (filter group? (cddr run-tests)))))

(define (filter keep? lst)
  (cond ((null? lst) '())
        ((keep? (car lst)) (cons (car lst) (filter keep? (cdr lst))))
        (else (filter keep? (cdr lst)))))
