;; The SRFI's own tests (tests/srfi/226/tests.sps) of the libraries of SRFI 226 there are (design.md
;; D4, "SRFI 226 and 248"; plan.md M15-59). The file is one R6RS program that imports every name of
;; the SRFI from the sample implementation's (control-features), so no driver runs it as it is: this
;; one reads it as data and evaluates its forms, in order, in the interaction environment, but those
;; that name what isn't there yet.
;;
;; core-<k>.scm includes this and calls (run-core-part k): compiled at once, the tests take a minute
;; together, so they run in three parts, each in a fresh context. A unit is a test, named by its
;; index among those that run; the other forms (definitions, test-begin and test-end) are in every part.

;; What the tests left out name. A name goes when its library comes, and its tests then run.
(define later
  '(;; M15-60: parameterizations, fluids, initial continuations, promises, conditions
    parameter? parameterization? current-parameterization call-with-parameterization temporarily
    define-fluid define-thread-fluid define-fluidified fluid-let fluid-let* fluid-parameter
    call-in-initial-continuation uncaught-exception-condition? non-continuable-violation?
    current-exception-handler delay force make-promise promise? stream-null stream-null?
    stream-pair? stream-car stream-cdr stream-cons stream-lambda for-each->stream stream->list
    ;; M16: threads
    make-thread make-thread-parameter make-thread-local tlref tlset! thread-join! thread-start!))

;; And the tests of what is there, but not yet as the SRFI has it: M15-60's guard returns from the
;; nearest default prompt, if that is nearer than the guard, and its parameterize and
;; with-exception-handler have their bodies in tail position, which R7RS doesn't ask of them.
(define later-tests
  '((test 43
      (guard (c ((eqv? c 42) c))
        (+ 1 (call-with-continuation-prompt (lambda () (raise 42))))))
    (test #t (call-with-tail-test
               (lambda (tail?)
                 (parameterize ((param 13))
                   (tail?)))))
    (test #t (call-with-tail-test
               (lambda (tail?)
                 (with-exception-handler
                   (lambda (con)
                     #f)
                   (lambda ()
                     (tail?))))))
    (test #t
      (with-continuation-mark 'in-tail-context? #t
        (parameterize (((make-parameter 0) 1))
          (call-with-immediate-continuation-mark 'in-tail-context? values))))))

(define (names-one-of? form names)
  (cond ((pair? form) (or (names-one-of? (car form) names) (names-one-of? (cdr form) names)))
        ((symbol? form) (memq form names))
        (else #f)))

(define env (interaction-environment))

(for-each (lambda (form) (eval form env))
  '((import (scheme base) (rename (chibi test) (test chibi-test))
            (srfi 226 prompt) (srfi 226 continuation) (srfi 226 inspection)
            (srfi 226 continuation-mark))
    ;; (control-features testing)'s: the values of both expressions, the second one's under a prompt
    ;; of its own, as each of the file's tests aborts to the default one or captures up to it.
    (define-syntax test
      (syntax-rules ()
        ((_ expected expr)
         (chibi-test (call-with-values (lambda () expected) list)
                     (call-with-values
                      (lambda () (call-with-continuation-prompt (lambda () expr)))
                      list)))))
    ;; What the tests use of (rnrs) that R7RS lacks.
    (define fx+ +)
    (define fx- -)
    (define fxzero? zero?)
    (define (put-string port string) (write-string string port))
    (define (open-string-output-port)
      (let ((port (open-output-string)))
        (values port (lambda () (get-output-string port)))))))

;; The file's forms that run, each test as (begin 'index test). The first form is the import.
(define (core-forms)
  (let loop ((forms (cdr (read-r6rs-forms "tests.sps"))) (i 0) (acc '()))
    (cond ((null? forms) (reverse acc))
          ((or (names-one-of? (car forms) later) (member (car forms) later-tests))
           (loop (cdr forms) i acc))
          ((and (pair? (car forms)) (eq? (caar forms) 'test))
           (loop (cdr forms) (+ i 1) (cons `(begin ',i ,(car forms)) acc)))
          (else (loop (cdr forms) i (cons (car forms) acc))))))

(define (test-index form)
  (and (pair? form) (eq? (car form) 'begin) (cadr (cadr form))))

(define (run-core-part k)
  (run-part "core-part.scm" 3 k (core-forms) test-index))
