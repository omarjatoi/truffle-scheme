;; SRFI 156's own test, tests/srfi/156/test-156.scm, run against (srfi 156). Upstream's file is the
;; sample implementation followed by its examples, each an (e.g. expression) that errs when the
;; expression is false, so including it would test its own definitions of is and isnt. This reads
;; it as data, leaves out its definitions of the five macros and of e.g., and evaluates the rest
;; as one body (design.md D14) in an environment of (scheme base), (srfi 1)'s filter, (srfi 156)
;; and the (chibi test) shim, where e.g. is a test-assert of the expression: 56 tests. The
;; vendored file is unedited (tests/srfi/README.md). The placeholder _ the examples write is
;; (scheme base)'s, which (srfi 156) re-exports, so it matches the library's literal.
(import (scheme base) (scheme eval) (scheme file) (scheme read) (chibi test))

(define sample-definitions '(infix/postfix extract-placeholders identity-syntax is isnt e.g.))

(define (sample-definition? form)
  (and (pair? form)
       (eq? (car form) 'define-syntax)
       (pair? (cdr form))
       (memq (cadr form) sample-definitions)))

(define (examples file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (cond ((eof-object? form) (reverse forms))
                ((sample-definition? form) (loop forms))
                (else (loop (cons form forms)))))))))

(test-begin "srfi-156")
(eval `(let ()
         (define-syntax e.g.
           (syntax-rules ()
             ((_ expression) (test-assert expression))))
         ,@(examples "test-156.scm")
         #t)
      (environment '(scheme base) '(only (srfi 1) filter) '(srfi 156) '(chibi test)))
(test-end)
