;; SRFI 115's own test, tests/srfi/115/contrib/duy-nguyen/srfi/115/test.sld, run unedited
;; (tests/srfi/README.md) in parts: test-<k>.scm includes this and calls (run-test-part k), and
;; tests.tsv's parts row runs the parts, each in a fresh context, in place of the file
;; (tests/srfi-ours/README.md, "Vendored, with a file too long to run whole"). Compiled at once,
;; the whole test takes longer than ConformanceRunner gives a file.
;;
;; - The file is a library, (srfi 115 test), whose run-tests procedure is the test. A part reads
;;   it as data and evaluates, through (tests parts), the library's imports (its cond-expand's
;;   else clause's (chibi test) among them, as for an implementation that isn't Larceny), then
;;   run-tests's body as top-level forms in the interaction environment: its definitions, its
;;   test-begin and test-end, and its share of the tests.
;; - A unit is one of the body's other forms, a test (or a let or cond-expand around some),
;;   named by its index: (begin 'i form), which evaluates as the form does. The parts are runs
;;   of consecutive units, and unit 44, the full-unicode cond-expand's 18 tests (graphemes among
;;   them), is a part of its own.

(define test-file "contrib/duy-nguyen/srfi/115/test.sld")

;; The units from `from` up to, but not including, `to`.
(define (units from to)
  (if (= from to) '() (cons from (units (+ from 1) to))))

(define parts
  (list (units 0 11) (units 11 22) (units 22 33) (units 33 44) (units 44 45) (units 45 56)
        (units 56 67)))

(define (declarations lib) (cddr lib))

(define (headed? form name) (and (pair? form) (eq? (car form) name)))

;; The library's import declarations, as import forms: its own, and its cond-expand's else
;; clause's.
(define (imports lib)
  (let loop ((decls (declarations lib)) (acc '()))
    (cond ((null? decls) (reverse acc))
          ((headed? (car decls) 'import) (loop (cdr decls) (cons (car decls) acc)))
          ((headed? (car decls) 'cond-expand)
           (let ((else-clause (assq 'else (cdr (car decls)))))
             (loop (cdr decls)
                   (append (reverse (let keep ((ds (cdr else-clause)))
                                      (cond ((null? ds) '())
                                            ((headed? (car ds) 'import) (cons (car ds) (keep (cdr ds))))
                                            (else (keep (cdr ds))))))
                           acc))))
          (else (loop (cdr decls) acc)))))

;; run-tests's body: the library's begin holds (define (run-tests) body ...).
(define (run-tests-body lib)
  (let loop ((decls (declarations lib)))
    (if (and (headed? (car decls) 'begin) (headed? (cadr (car decls)) 'define))
        (cddr (cadr (car decls)))
        (loop (cdr decls)))))

(define (declaration? form)
  (and (pair? form) (memq (car form) '(define define-syntax test-begin test-end)) #t))

(define (unit-forms)
  (let ((lib (car (read-forms test-file))))
    (append (imports lib)
            (let loop ((body (run-tests-body lib)) (i 0) (acc '()))
              (cond ((null? body) (reverse acc))
                    ((declaration? (car body)) (loop (cdr body) i (cons (car body) acc)))
                    (else (loop (cdr body) (+ i 1) (cons `(begin ',i ,(car body)) acc))))))))

(define (unit-name form)
  (and (headed? form 'begin) (pair? (cdr form)) (headed? (cadr form) 'quote) (cadr (cadr form))))

(define (run-test-part k)
  (run-part (string-append "test-" (number->string k) ".scm") parts k (unit-forms) unit-name))
