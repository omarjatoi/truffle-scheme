;; SRFI 175's own test, tests/srfi/175/srfi/tests.scm, with each of its checks counted. That file is
;; an R7RS program, which also runs as it is, but its checks (its want macro) print a line when
;; they fail and go on, so the program ends normally either way and counts as one passing test.
;; So this reads the file's forms, drops its import and its want, and evaluates the rest as one
;; body, as the r6rs-program driver does (tests/srfi-ours/drivers), with a want that is a test of
;; (chibi test): each check is a test that passes or fails. The vendored file is unedited
;; (tests/srfi/README.md); it is in the working directory (tests/srfi-ours/README.md).
(import (scheme base) (scheme eval) (scheme file) (scheme read))

(define (want-definition? form)
  (and (pair? form) (eq? (car form) 'define-syntax) (pair? (cdr form)) (eq? (cadr form) 'want)))

(define forms
  (call-with-input-file "srfi/tests.scm"
    (lambda (port)
      (let loop ((forms '()))
        (let ((form (read port)))
          (cond ((eof-object? form) (reverse forms))
                ((or (want-definition? form) (and (pair? form) (eq? (car form) 'import)))
                 (loop forms))
                (else (loop (cons form forms)))))))))

(eval `(let ()
         (define-syntax want
           (syntax-rules ()
             ((_ right-answer (proc args ...)) (test right-answer (proc args ...)))))
         (test-begin "srfi-175-tests")
         ,@forms
         (test-end "srfi-175-tests"))
      (environment '(scheme base) '(scheme file) '(scheme read) '(scheme write) '(chibi test)
                   '(srfi 175)))
