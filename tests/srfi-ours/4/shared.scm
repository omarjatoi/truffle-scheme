;; SRFI 4's own test, tests/srfi/4/contrib/cowan/srfi/4/shared-tests.scm, a check at a time. Its
;; repository's chibi-tests.scm, which includes it as "srfi/4/shared-tests.scm" from the top of
;; contrib/cowan, isn't vendored: a program here includes from its own directory. The file reports
;; each check as a line of output, "Try <expression> is same as <expected>? OK" or "... FAIL",
;; and ends normally either way (tests/srfi-ours/README.md, "Counting"). This reads it as data,
;; evaluates its forms as one body, in the environment of chibi-tests.scm's imports, with each form
;; that is no definition run on its own, its output kept, and an error caught; and reports each
;; line of its output that is a check as a test of the (chibi test) shim, which passes if the line
;; ends in "OK", named by the form and the line's expression, and a form that raised an error as a
;; test that fails. The vendored file is not edited.
;;
;; Its f32 and f64 tests make their vectors from exact integers, (make-f32vector 3 3) first, which
;; SRFI 4 makes an error: those two forms fail at once, rows of tests/srfi/README.md's Exceptions.
(import (scheme base) (scheme cxr) (scheme eval) (scheme file) (scheme read) (scheme write) (chibi test))

(define file "contrib/cowan/srfi/4/shared-tests.scm")
(define imports '((scheme base) (scheme write) (srfi 4)))

(define (read-all file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (if (eof-object? form)
              (reverse forms)
              (loop (cons form forms))))))))

(define (definition? form)
  (and (pair? form) (memq (car form) '(define define-syntax define-record-type define-values))))

(define (written x)
  (let ((out (open-output-string)))
    (write x out)
    (get-output-string out)))

;; A form's name: its operator and first operand, unquoted ("test c64", "integral-tests u8?").
(define (form-name form)
  (cond ((not (pair? form)) (written form))
        ((not (pair? (cdr form))) (written (car form)))
        (else
         (let ((x (cadr form)))
           (string-append (written (car form)) " "
                          (written (if (and (pair? x) (eq? (car x) 'quote) (pair? (cdr x))) (cadr x) x)))))))

;; (name done output) or (name error output condition) for each form that is no definition.
(define results
  (eval `(%let ()
           (define %results '())
           (define (%run name thunk)
             (let ((out (open-output-string)))
               (guard (e (#t (set! %results (cons (list name 'error (get-output-string out) e) %results))))
                 (parameterize ((current-output-port out)) (thunk))
                 (set! %results (cons (list name 'done (get-output-string out)) %results)))))
           ,@(map (lambda (form)
                    (if (definition? form) form `(%run ,(form-name form) (lambda () ,form))))
                  (read-all file))
           (reverse %results))
        (apply environment '(rename (only (scheme base) let) (let %let)) imports)))

(define (lines text)
  (let loop ((chars (string->list text)) (line '()) (out '()))
    (cond ((null? chars)
           (reverse (if (null? line) out (cons (list->string (reverse line)) out))))
          ((char=? (car chars) #\newline)
           (loop (cdr chars) '() (cons (list->string (reverse line)) out)))
          (else (loop (cdr chars) (cons (car chars) line) out)))))

(define (prefix? p s)
  (and (<= (string-length p) (string-length s)) (string=? p (substring s 0 (string-length p)))))

(define (suffix? p s)
  (and (<= (string-length p) (string-length s))
       (string=? p (substring s (- (string-length s) (string-length p)) (string-length s)))))

;; A check's line up to its first " is ": "Try <expression>".
(define (check-name line)
  (let loop ((i 4))
    (cond ((> (+ i 4) (string-length line)) line)
          ((string=? (substring line i (+ i 4)) " is ") (substring line 0 i))
          (else (loop (+ i 1))))))

(test-begin "srfi-4")
(for-each
 (lambda (result)
   (let ((name (car result)))
     (for-each (lambda (line)
                 (when (prefix? "Try " line)
                   (test-assert (string-append name ": " (check-name line)) (suffix? "OK" line))))
               (lines (caddr result)))
     (when (eq? (cadr result) 'error)
       (test-assert (string-append name ": " "error") #f))))
 results)
(test-end "srfi-4")
(test-exit)
