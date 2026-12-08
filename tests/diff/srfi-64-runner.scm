;; SRFI 64 against chibi-scheme's: what a runner of test-runner-null's callbacks sees of each test
;; and group, and the counts. The simple runner's output is the implementation's (the SRFI's
;; test-end: "in an implementation-defined manner"), so this prints its own. Three departures of
;; chibi's are left out: a test-error's actual-value, which chibi sets to whether the error was
;; raised, where the SRFI's is "the actual non-error result value"; test-apply with a string
;; specifier, which chibi applies as a procedure, where the SRFI's specifier "has the same form as
;; one used for test-skip"; and the runner an outermost test-group installs, which chibi leaves
;; installed, where the SRFI's test-group is a test-begin and a test-end, which "will uninstall
;; it".
(import (scheme base) (scheme write) (srfi 64))

(define (show . items)
  (for-each (lambda (item) (write item) (display " ")) items)
  (newline))

(define (printing-runner values?)
  (let ((runner (test-runner-null)))
    (test-runner-on-group-begin! runner
                                 (lambda (r name count) (show 'group-begin name count (test-runner-group-path r))))
    (test-runner-on-group-end! runner
                               (lambda (r) (show 'group-end (test-runner-group-stack r))))
    (test-runner-on-test-end! runner
                              (lambda (r)
                                (apply show 'test (test-runner-test-name r) (test-result-kind r)
                                       (if (test-passed? r) 'passed 'not-passed)
                                       (if values?
                                           (list (test-result-ref r 'expected-value)
                                                 (test-result-ref r 'actual-value))
                                           '()))))
    (test-runner-on-bad-count! runner
                               (lambda (r count expected) (show 'bad-count count expected)))
    (test-runner-on-final! runner
                           (lambda (r)
                             (show 'final
                                   (test-runner-pass-count r) (test-runner-fail-count r)
                                   (test-runner-xpass-count r) (test-runner-xfail-count r)
                                   (test-runner-skip-count r))))
    runner))

(test-with-runner (printing-runner #f)
  (test-begin "errors")
  (test-error "error" #t (vector-ref (vector 1 2) 5))
  (test-error "no error" #t (+ 1 1))
  (test-error (car '()))
  (test-error "raise" #t (raise 'some-object))
  (test-end "errors"))

(test-with-runner (printing-runner #t)
  (test-begin "all")
  (test-assert "assert" (pair? '(1)))
  (test-assert "assert false" (null? '(1)))
  (test-eqv "eqv" 4 (+ 2 2))
  (test-eq "eq" 'a 'a)
  (test-equal "equal" '(1 #(2) "three") (list 1 (vector 2) "three"))
  (test-equal "equal fails" '(1) (list 2))
  (test-approximate "approximate" 3.0 3.001 0.01)
  (test-equal 10 (* 2 5))

  (test-group "skipping"
    (test-skip "skipped")
    (test-assert "skipped" #t)
    (test-assert "not skipped" #t)
    (test-skip 2)
    (test-assert "second skip 1" #t)
    (test-assert "second skip 2" #t)
    (test-assert "after the skips" #t))
  (test-assert "skip ends with the group" #t)

  (test-group "expected failures"
    (test-expect-fail "fails")
    (test-assert "fails" #f)
    (test-expect-fail "passes")
    (test-assert "passes" #t)
    (test-expect-fail (test-match-all (test-match-nth 1 2) "third"))
    (test-assert "third" #f)
    (test-assert "third" #t))

  (test-group "specifiers"
    (test-skip (test-match-any "a" "c"))
    (test-assert "a" #t)
    (test-assert "b" #t)
    (test-assert "c" #t))

  (test-begin "counted" 2)
  (test-assert #t)
  (test-end "counted")

  (test-group-with-cleanup "cleanup"
    (test-assert "in cleanup group" #t)
    (show 'cleaning-up))

  (test-apply (test-runner-current) (test-match-name "y")
              (lambda ()
                (test-assert "x" #t)
                (test-assert "y" #t)))

  (test-end "all"))

;; With no current runner, test-begin installs the factory's, and the outermost test-end uninstalls it
;; after its on-final.
(test-runner-factory (lambda () (printing-runner #t)))
(show 'before (test-runner-current))
(test-begin "installed")
(test-assert "x" #t)
(show 'inside (test-runner? (test-runner-current)))
(test-end "installed")
(show 'after (test-runner-current))
