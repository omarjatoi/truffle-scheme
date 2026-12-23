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
;; - (read-r6rs-forms file): an R6RS program's or library's, its #!r6rs taken as the comment R6RS
;;   §4.2.3 makes it and its brackets as the parentheses R6RS §4.2.1 makes them (R7RS reserves them).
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
  (export read-forms read-r6rs-forms test-group-name part-forms run-part)
  (import (scheme base) (scheme eval) (scheme file) (scheme read) (scheme repl))
  (begin
    (define (read-forms file)
      (call-with-input-file file read-all))

    (define (read-all in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (if (eof-object? form)
              (reverse forms)
              (loop (cons form forms))))))

    (define (read-r6rs-forms file)
      (read-all (open-input-string (program-text file))))

    ;; The text of the file, a line at a time, with an #!r6rs at the start of a line blanked, and its
    ;; brackets parentheses.
    (define (program-text file)
      (call-with-input-file file
        (lambda (in)
          (let ((out (open-output-string)))
            (let loop ()
              (let ((line (read-line in)))
                (unless (eof-object? line)
                  (write-string (blank-directive line) out)
                  (newline out)
                  (loop))))
            (parenthesize (get-output-string out))))))

    ;; Each [ and ] outside a string, a |symbol|, a character and a comment as ( and ). The state is
    ;; code, string, bar (a |symbol|), line (a ; comment) or a block comment's depth.
    (define (parenthesize text)
      (let loop ((chars (string->list text)) (out '()) (state 'code))
        (define (next n new-state)
          (loop (list-tail chars n) (append (reverse (list-head chars n)) out) new-state))
        (cond ((null? chars) (list->string (reverse out)))
              ((integer? state)
               (cond ((starts-with? chars '(#\| #\#)) (next 2 (if (= state 1) 'code (- state 1))))
                     ((starts-with? chars '(#\# #\|)) (next 2 (+ state 1)))
                     (else (next 1 state))))
              ((memq state '(string bar))
               (let ((end (if (eq? state 'string) #\" #\|)))
                 (cond ((char=? (car chars) #\\) (next (if (pair? (cdr chars)) 2 1) state))
                       ((char=? (car chars) end) (next 1 'code))
                       (else (next 1 state)))))
              ((eq? state 'line) (next 1 (if (char=? (car chars) #\newline) 'code 'line)))
              ((starts-with? chars '(#\# #\|)) (next 2 1))
              ((starts-with? chars '(#\# #\\)) (next (if (pair? (cddr chars)) 3 2) 'code))
              ((char=? (car chars) #\") (next 1 'string))
              ((char=? (car chars) #\|) (next 1 'bar))
              ((char=? (car chars) #\;) (next 1 'line))
              ((char=? (car chars) #\[) (loop (cdr chars) (cons #\( out) 'code))
              ((char=? (car chars) #\]) (loop (cdr chars) (cons #\) out) 'code))
              (else (next 1 'code)))))

    ;; As a list of characters: a loop of string-ref here meets a deoptimization cycle when compiled
    ;; at once (the PR of plan.md M15-03, "Follow-ups").
    (define (blank-directive line)
      (let skip ((chars (string->list line)) (blanks '()))
        (cond ((and (pair? chars) (memv (car chars) '(#\space #\tab)))
               (skip (cdr chars) (cons (car chars) blanks)))
              ((starts-with? chars (string->list "#!r6rs"))
               (list->string (append (reverse blanks) (string->list "      ") (list-tail chars 6))))
              (else line))))

    (define (starts-with? chars prefix)
      (or (null? prefix)
          (and (pair? chars) (char=? (car chars) (car prefix)) (starts-with? (cdr chars) (cdr prefix)))))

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
