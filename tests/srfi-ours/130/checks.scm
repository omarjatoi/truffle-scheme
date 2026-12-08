;; SRFI 130's own test, tests/srfi/130/srfi-130-test.scm, with each of its checks counted. That
;; file is an R7RS program, which also runs as it is, but its checks, (or expr (fail 'name)), print
;; a line when they fail and go on, so the program ends normally either way and counts as one
;; passing test. So this reads the file's forms, drops its import, and evaluates the rest as one
;; body, as tests/srfi-ours/175/checks.scm does, with each check a test of (chibi test) named
;; after its token and its place among the checks with that token ("string-index 3"). The vendored
;; file is unedited (tests/srfi/README.md); it is in the working directory
;; (tests/srfi-ours/README.md).
;;
;; Its strings are its cond-expand's else clause's, ASCII: the expected results of its checks are
;; written for them. With the full-unicode clause's, whose ABCDEF starts with U+00C0, six checks
;; of string-index and string-skip with (lambda (c) (char>? c #\d)) expect 4, the index of #\e,
;; where U+00C0 is already char>? #\d, so 0 is right. The file as it is, which runs too, takes
;; the full-unicode clause; tests/srfi-ours/13/ test wide strings.
(import (scheme base) (scheme eval) (scheme file) (scheme read))

(define counts '())

;; (or expr ... (fail 'token)) -> its token, else #f.
(define (check-token form)
  (and (pair? form) (eq? (car form) 'or) (list? form) (> (length form) 2)
       (let ((last-form (list-ref form (- (length form) 1))))
         (and (pair? last-form) (eq? (car last-form) 'fail) (pair? (cdr last-form))
              (pair? (cadr last-form)) (eq? (car (cadr last-form)) 'quote)
              (cadr (cadr last-form))))))

(define (check-name token)
  (let* ((entry (assq token counts))
         (n (if entry (+ (cdr entry) 1) 1)))
    (set! counts (cons (cons token n) counts))
    (string-append (symbol->string token) " " (number->string n))))

(define (unicode-cond-expand? form)
  (and (pair? form) (eq? (car form) 'cond-expand) (assq 'full-unicode (cdr form))
       (assq 'else (cdr form)) #t))

(define (check->test form token)
  (let loop ((exprs (cdr form)) (kept '()))
    (if (null? (cdr exprs))
        `(test-assert ,(check-name token) (or ,@(reverse kept)))
        (loop (cdr exprs) (cons (car exprs) kept)))))

(define forms
  (call-with-input-file "srfi-130-test.scm"
    (lambda (port)
      (let loop ((forms '()))
        (let ((form (read port)))
          (cond ((eof-object? form) (reverse forms))
                ((and (pair? form) (eq? (car form) 'import)) (loop forms))
                ((unicode-cond-expand? form) (loop (cons `(begin ,@(cdr (assq 'else (cdr form)))) forms)))
                ((check-token form) => (lambda (token) (loop (cons (check->test form token) forms))))
                (else (loop (cons form forms)))))))))

(eval `(let ()
         (test-begin "srfi-130-test")
         ,@forms
         (test-end "srfi-130-test"))
      (environment '(scheme base) '(scheme write) '(only (scheme char) char-whitespace?)
                   '(chibi test) '(srfi 130)))
