;; Tests of SRFI 64 (ours), beside its own meta-test.scm: the exported names that test leaves out,
;; the simple runner's output (what the SRFI test runner reads, tests/srfi-ours/README.md), and
;; the runner test-begin installs, from the factory, and test-end uninstalls.
(import (scheme base) (scheme eval) (scheme inexact) (scheme write) (srfi 64))

(define (output-of thunk)
  (let ((port (open-output-string)))
    (parameterize ((current-output-port port))
      (thunk))
    (get-output-string port)))

;; What a test-runner-null with these callbacks logs while thunk runs.
(define (events thunk)
  (let ((runner (test-runner-null))
        (log '()))
    (define (note . event) (set! log (cons event log)))
    (test-runner-on-group-begin! runner (lambda (r name count) (note 'group-begin name count)))
    (test-runner-on-group-end! runner (lambda (r) (note 'group-end (test-runner-group-stack r))))
    (test-runner-on-test-begin! runner (lambda (r) (note 'test-begin (test-runner-test-name r))))
    (test-runner-on-test-end! runner (lambda (r) (note 'test-end (test-result-kind r) (if (test-passed? r) #t #f))))
    (test-runner-on-bad-count! runner (lambda (r count expected) (note 'bad-count count expected)))
    (test-runner-on-bad-end-name! runner (lambda (r begin end) (note 'bad-end-name begin end)))
    (test-runner-on-final! runner (lambda (r) (note 'final (test-runner-pass-count r))))
    (test-with-runner runner (thunk))
    (reverse log)))

;; Just the events of the tests' ends.
(define (filter-events log)
  (cond ((null? log) '())
        ((eq? (caar log) 'test-end) (cons (car log) (filter-events (cdr log))))
        (else (filter-events (cdr log)))))

;; Outside any group, so a runner is installed, then uninstalled.
(define installed (test-runner-current))
(define simple-output
  (output-of (lambda ()
               (test-begin "simple")
               (test-assert "passes" #t)
               (test-equal "fails" 1 2)
               (test-expect-fail 1)
               (test-assert "expected to fail" #f)
               (test-expect-fail 1)
               (test-assert "passes unexpectedly" #t)
               (test-skip 1)
               (test-assert "skipped" #t)
               (test-error "raises" #t (raise 'oops))
               (test-assert "raises unexpectedly" (raise 'oops))
               (test-end "simple"))))
(define uninstalled (test-runner-current))
(define uninstalled-by-group
  (begin (output-of (lambda () (test-group "a group" (test-assert #t))))
         (test-runner-current)))

(define factory-runners 0)
(define factory-output
  (let ((saved (test-runner-factory)))
    (test-runner-factory (lambda ()
                           (set! factory-runners (+ factory-runners 1))
                           (test-runner-null)))
    (let ((output (output-of (lambda ()
                               (test-begin "with the factory's runner")
                               (test-assert #f)
                               (test-end)))))
      (test-runner-factory saved)
      output)))

(test-begin "srfi-64-api")

(test-group "the runner test-begin installs"
  (test-eq "none before" #f installed)
  (test-eq "none after test-end" #f uninstalled)
  (test-eq "none after an outermost test-group" #f uninstalled-by-group)
  (test-equal "the factory's" '(1 "") (list factory-runners factory-output))
  (test-assert "test-runner-get with none is an error"
               (guard (e (#t #t)) (test-with-runner #f (test-runner-get)) #f)))

(test-group "the simple runner's output"
  (test-equal (string-append
               "%%%% Starting test simple\n"
               "FAIL fails\n"
               "  group: simple\n"
               "  form: 2\n"
               "  expected value: 1\n"
               "  returned value: 2\n"
               "XPASS passes unexpectedly\n"
               "  group: simple\n"
               "  form: #t\n"
               "  returned value: #t\n"
               "FAIL raises unexpectedly\n"
               "  group: simple\n"
               "  form: (raise (quote oops))\n"
               "  raised: oops\n"
               "# of expected passes      2\n"
               "# of expected failures    1\n"
               "# of unexpected successes 1\n"
               "# of unexpected failures  2\n"
               "# of skipped tests        1\n")
              simple-output)
  (test-equal "an unnamed test's failure, and an error object"
              "FAIL\n  form: (error \"bad\" 1 \"two\")\n  raised: bad 1 \"two\"\n"
              (output-of (lambda ()
                           (let ((r (test-runner-simple)))
                             (test-with-runner r (test-assert (error "bad" 1 "two")))))))
  (test-equal "a bad count"
              (string-append "%%%% Starting test counted\n"
                             "*** Total number of tests was 1 but should be 2. ***\n"
                             "*** Discrepancy indicates testsuite error or exceptions. ***\n"
                             "# of expected passes      1\n")
              (output-of (lambda ()
                           (test-with-runner (test-runner-simple)
                             (test-begin "counted" 2)
                             (test-assert #t)
                             (test-end "counted")))))
  (test-assert "a bad end name is an error"
               (guard (e ((error-object? e) #t))
                 (output-of (lambda ()
                              (test-with-runner (test-runner-simple)
                                (test-begin "a")
                                (test-end "b"))))
                 #f)))

(test-group "the callbacks"
  (test-equal '((group-begin "g" 2)
                (test-begin "t")
                (test-end pass #t)
                (test-begin "")
                (test-end fail #f)
                (test-begin "")
                (test-end pass #t)
                (bad-count 3 2)
                (group-end ("g"))
                (final 2))
              (events (lambda ()
                        (test-begin "g" 2)
                        (test-assert "t" #t)
                        (test-eq 'a 'b)
                        (test-approximate 1.0 1.05 0.1)
                        (test-end "g"))))
  (test-equal "on-bad-end-name gets the begin name, then the end name"
              '(bad-end-name "begun" "ended")
              (list-ref (events (lambda () (test-begin "begun") (test-end "ended"))) 1))
  (test-assert "the simple runner's callbacks"
               (let ((r (test-runner-simple)))
                 (and (eq? (test-runner-on-group-begin r) test-on-group-begin-simple)
                      (eq? (test-runner-on-group-end r) test-on-group-end-simple)
                      (eq? (test-runner-on-test-begin r) test-on-test-begin-simple)
                      (eq? (test-runner-on-test-end r) test-on-test-end-simple)
                      (eq? (test-runner-on-final r) test-on-final-simple)
                      (eq? (test-runner-on-bad-count r) test-on-bad-count-simple)
                      (eq? (test-runner-on-bad-end-name r) test-on-bad-end-name-simple)))))

(test-group "test-approximate and test-eq"
  (test-approximate 1.0 1.05 0.1)
  (test-approximate "named" 3.14 (* 4 (atan 1)) 0.01)
  (test-approximate "complex" 1+i 1.01+0.99i 0.02)
  (test-eq 'a (car '(a)))
  (test-eq "named" '() '())
  (test-equal "out of range fails" '(fail)
              (map cadr (filter-events (events (lambda () (test-approximate 1.0 1.2 0.1)))))))

(test-group "test-read-eval-string"
  (test-equal 7 (test-read-eval-string "(+ 3 4)"))
  (test-error (test-read-eval-string "(+ 3"))
  (test-equal #\newline (test-read-eval-string "#\\newline"))
  (test-error (test-read-eval-string "#\\newlin"))
  (test-error "junk after the datum" #t (test-read-eval-string "(+ 3 4) "))
  (test-equal "in an environment" 3
              (test-read-eval-string "(car '(3))" (environment '(scheme base)))))

(test-group "result properties"
  (let ((r (test-runner-null)))
    (test-result-alist! r '((a . 1) (b . 2)))
    (test-result-remove r 'a)
    (test-equal "test-result-remove" '((b . 2)) (test-result-alist r))
    (test-result-clear r)
    (test-equal "test-result-clear" '() (test-result-alist r))
    (test-equal "test-result-kind of no test" #f (test-result-kind r))
    (test-result-set! r 'result-kind 'xpass)
    (test-assert "test-passed? of an xpass" (test-passed? r))
    (test-runner-aux-value! r 'aux)
    (test-eq "the aux value" 'aux (test-runner-aux-value r))
    (let ((stack #f))
      (test-with-runner r
        (test-begin "outer")
        (test-begin "inner")
        (set! stack (test-runner-group-stack r))
        (test-end "inner")
        (test-end "outer"))
      (test-equal "the group stack, innermost first" '("inner" "outer") stack))
    (test-runner-reset r)
    (test-equal "test-runner-reset" '(0 () ()) (list (test-runner-pass-count r) (test-runner-group-stack r) (test-result-alist r)))
    (test-assert "test-runner?" (and (test-runner? r) (not (test-runner? 'r)))))
  (test-equal "the current test's kind, from inside it" '(xfail)
              (let ((kinds '()))
                (events (lambda ()
                          (test-expect-fail 1)
                          (test-assert (begin (set! kinds (cons (test-result-kind) kinds)) #f))))
                kinds)))

(test-group "test-apply and the specifiers"
  (test-equal "only the tests test-apply names run"
              '((test-end skip #f) (test-end pass #t) (test-end skip #f))
              (filter-events
               (events (lambda ()
                         (test-apply (test-runner-current) "b"
                                     (lambda ()
                                       (test-assert "a" #t)
                                       (test-assert "b" #t)
                                       (test-assert "c" #t)))))))
  (test-equal "test-match-any and test-match-nth"
              '(skip pass skip)
              (map cadr (filter-events
                         (events (lambda ()
                                   (test-skip (test-match-any "x" (test-match-nth 3)))
                                   (test-assert "x" #t)
                                   (test-assert "y" #t)
                                   (test-assert "z" #t))))))
  (test-equal "with no specifier, every test runs"
              '((test-end pass #t) (test-end fail #f))
              (filter-events
               (events (lambda ()
                         (test-apply (lambda ()
                                       (test-assert "a" #t)
                                       (test-assert "b" #f)))))))
  (test-error "a specifier of another type is an error" #t (test-skip 'not-a-specifier)))

(test-group "test-group-with-cleanup"
  (test-equal '(body cleanup)
              (let ((log '()))
                (events (lambda ()
                          (test-group-with-cleanup "g"
                            (set! log (cons 'body log))
                            (set! log (cons 'cleanup log)))))
                (reverse log))))

(test-end "srfi-64-api")

;; Every test passed, so this ends the program with 0, from the runner test-end uninstalled.
(test-exit)
