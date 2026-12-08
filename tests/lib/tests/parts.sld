;; Running a vendored SRFI test in parts (tests/srfi-ours/README.md, "A vendored file run in
;; parts"; design.md D21, "How the tests run"): a test too long for one file, compiled at once,
;; runs as part programs of ours, each in a fresh context, which a `parts` row of the SRFI's
;; tests.tsv names, so the runner doesn't run the file whole.
;;
;; A part program reads the file's forms as data, finds the units in them (the test groups, say,
;; or a library's run-tests body), and evaluates its share in the interaction environment, where
;; import is a form like the others:
;;
;;   (import (scheme base) (tests parts))
;;   (run-part "test-1.scm" parts 1 (read-forms "test.scm") test-group-name)
;;
;; - (read-forms file): the file's data, in order.
;; - (test-group-name form): a (test-group name ...) form's name, else #f.
;; - (part-forms who parts k forms unit-name): forms as part k runs them: every form unit-name
;;   gives #f for (what every part needs: imports, definitions, test-begin and test-end), and the
;;   units, the forms unit-name names, that part k names, in the file's order. `parts` is a list
;;   of parts, each a list of unit names (compared with equal?); or n, an exact integer: the
;;   units in n runs of consecutive ones, as even as possible. It signals an error, naming `who`,
;;   unless each unit's name is the file's once and the parts name each unit once and nothing
;;   else, so the parts together run every test of the file, once.
;; - (run-part who parts k forms unit-name): evaluates part-forms in the interaction environment,
;;   in order.

(define-library (tests parts)
  (export read-forms test-group-name part-forms run-part)
  (import (scheme base) (scheme eval) (scheme file) (scheme read) (scheme repl))
  (begin
    (define (read-forms file)
      (call-with-input-file file
        (lambda (in)
          (let loop ((forms '()))
            (let ((form (read in)))
              (if (eof-object? form)
                  (reverse forms)
                  (loop (cons form forms))))))))

    (define (test-group-name form)
      (and (pair? form) (eq? (car form) 'test-group) (pair? (cdr form)) (cadr form)))

    (define (count-equal x lst)
      (let loop ((lst lst) (n 0))
        (cond ((null? lst) n)
              ((equal? x (car lst)) (loop (cdr lst) (+ n 1)))
              (else (loop (cdr lst) n)))))

    (define (list-head lst n)
      (if (= n 0) '() (cons (car lst) (list-head (cdr lst) (- n 1)))))

    ;; n runs of consecutive names, as even as possible.
    (define (consecutive names n)
      (let ((size (length names)))
        (let loop ((k 1) (rest names) (acc '()))
          (if (> k n)
              (reverse acc)
              (let ((take (- (quotient (* k size) n) (quotient (* (- k 1) size) n))))
                (loop (+ k 1) (list-tail rest take) (cons (list-head rest take) acc)))))))

    (define (part-forms who parts k forms unit-name)
      (let* ((names (let loop ((forms forms) (acc '()))
                      (cond ((null? forms) (reverse acc))
                            ((unit-name (car forms)) => (lambda (name) (loop (cdr forms) (cons name acc))))
                            (else (loop (cdr forms) acc)))))
             (table (if (integer? parts) (consecutive names parts) parts))
             (named (apply append table)))
        (for-each (lambda (name)
                    (if (not (= 1 (count-equal name names)))
                        (error (string-append who ": a unit's name isn't the file's once") name)))
                  names)
        (if (not (and (= (length named) (length names))
                      (let loop ((names names))
                        (or (null? names)
                            (and (= 1 (count-equal (car names) named)) (loop (cdr names)))))))
            (error (string-append who ": the parts don't name each unit of the file once") names table))
        (if (not (and (exact-integer? k) (<= 1 k (length table))))
            (error (string-append who ": no such part") k (length table)))
        (let ((mine (list-ref table (- k 1))))
          (let loop ((forms forms) (acc '()))
            (cond ((null? forms) (reverse acc))
                  ((unit-name (car forms))
                   => (lambda (name)
                        (loop (cdr forms) (if (member name mine) (cons (car forms) acc) acc))))
                  (else (loop (cdr forms) (cons (car forms) acc))))))))

    (define (run-part who parts k forms unit-name)
      (let ((env (interaction-environment)))
        (for-each (lambda (form) (eval form env))
                  (part-forms who parts k forms unit-name))))))
