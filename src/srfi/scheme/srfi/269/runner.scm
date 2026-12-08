;; SRFI 269's default test runner: ours (src/srfi/scheme/srfi/srfi.269.sld). It runs what it is
;; sent at once, by SRFI 64, so a program's SRFI 269 tests are counted and reported as SRFI 64's
;; are: an assertion is a test-assert, named after its context and its description (else its
;; body); a test and a suite are each a test-group named after its description. A test's body gets
;; an empty context, and an error that leaves it fails one more test, named after the test.
;; Metadata, the definition's and the load's, is not used. As the SRFI asks of a runner, it
;; signals an assertion in a suite outside a test, and a test or a suite inside a test; a message
;; of another type is an error too.

;; Where the runner is: in no test or suite (top), a suite's body (suite) or a test's (test).
(define place (make-parameter 'top))

(define (srfi-64-runner message)
  (let ((type (ref message 'type)))
    (case type
      ((runner/run-assertion) (run-assertion (ref message 'assertion)))
      ((runner/load-test) (run-test (ref message 'test)))
      ((runner/load-suite) (run-suite (ref message 'suite)))
      (else (error "SRFI 269's test runner: a message of an unknown type" message)))))

(define (ref alist key)
  (let ((entry (assq key alist)))
    (if entry
        (cdr entry)
        (error "SRFI 269's test runner: no key in the message" key alist))))

;; Runs thunk in a group named name if no SRFI 64 runner is current, as at top level: test-begin
;; then installs one, and test-end reports and uninstalls it.
(define (in-runner name thunk)
  (if (test-runner-current)
      (thunk)
      (test-group name (thunk))))

(define (written object)
  (let ((port (open-output-string)))
    (write object port)
    (get-output-string port)))

(define (assertion-name assertion)
  (let ((description (assq 'assertion/description assertion))
        (context (ref assertion 'assertion/context)))
    (let loop ((parts (append context
                              (list (if description
                                        (cdr description)
                                        (written (ref assertion 'assertion/body)))))))
      (if (null? (cdr parts))
          (car parts)
          (string-append (car parts) ": " (loop (cdr parts)))))))

;; The value of the assertion's body when it is true (the SRFI's is), else #f. The body runs inside
;; the test-assert, so SRFI 64's test-skip skips it; an assertion nested in it is a test of its
;; own, run first, after which the outer test's result properties are as test-assert left them.
(define (run-assertion assertion)
  (when (eq? (place) 'suite)
    (error "is: an assertion in a suite must be in a test" (ref assertion 'assertion/body)))
  (let ((thunk (ref assertion 'assertion/body-thunk))
        (body (ref assertion 'assertion/body))
        (name (assertion-name assertion))
        (value #f))
    (in-runner name
               (lambda ()
                 (test-assert name
                              (let* ((runner (test-runner-get))
                                     (properties (test-result-alist runner))
                                     (outcome (guard (e (#t (cons #f e)))
                                                (cons #t (thunk)))))
                                (test-result-alist! runner properties)
                                (test-result-set! runner 'source-form body)
                                (if (car outcome)
                                    (begin (set! value (cdr outcome))
                                           value)
                                    (raise (cdr outcome)))))))
    value))

(define (run-test test)
  (let ((description (ref test 'test/description))
        (procedure (ref test 'test/body-procedure)))
    (when (eq? (place) 'test)
      (error "test: a test inside a test" description))
    (test-group description
                (parameterize ((place 'test))
                  (guard (e (#t (failed-test description e)))
                    (procedure '()))))))

;; A test whose body raised: one failing SRFI 64 test, named after it, with what was raised.
(define (failed-test description raised)
  (test-assert description
               (begin (test-result-remove (test-runner-get) 'source-form)
                      (raise raised))))

(define (run-suite suite)
  (let ((description (ref suite 'suite/description))
        (thunk (ref suite 'suite/body-thunk)))
    (when (eq? (place) 'test)
      (error "suite: a suite inside a test" description))
    (test-group description
                (parameterize ((place 'suite))
                  (thunk)))))

(set-default-test-runner! srfi-64-runner)
