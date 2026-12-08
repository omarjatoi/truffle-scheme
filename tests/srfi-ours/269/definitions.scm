;; Tests of SRFI 269's definitions (ours): the entities and messages is, testing, test, test-loader,
;; suite, suite-loader and define-suite make, read from a runner that logs them, as the SRFI's
;; definitions-test.scm does; and what the default runner makes of them, under a SRFI 64 runner
;; that records the results.
(import (scheme base)
        (scheme write)
        (srfi 64)
        (srfi 269)
        (only (rename (srfi 269) (metadata info) (test check-test)) info check-test))

;; The messages thunk sends, under a runner that logs them and returns value.
(define (messages-with value thunk)
  (let ((log '()))
    (parameterize ((current-test-runner (lambda (message)
                                          (set! log (cons message log))
                                          value)))
      (thunk))
    (reverse log)))

(define (messages thunk)
  (messages-with 'runner-value thunk))

(define (ref alist key)
  (let ((entry (assq key alist)))
    (if entry (cdr entry) (list 'missing key))))

(define (keys alist)
  (map car alist))

(define (raises? thunk)
  (guard (e (#t #t))
    (thunk)
    #f))

;; The SRFI 64 results of running thunk under the default runner: each test's name, its kind and
;; its group path, and the counts.
(define (results thunk)
  (let ((runner (test-runner-null))
        (seen '()))
    (test-runner-on-test-end! runner
                              (lambda (r)
                                (set! seen (cons (list (test-runner-test-name r)
                                                       (test-result-kind r)
                                                       (test-runner-group-path r))
                                                 seen))))
    (test-with-runner runner (thunk))
    (list (reverse seen)
          (list (test-runner-pass-count runner) (test-runner-fail-count runner)
                (test-runner-xfail-count runner) (test-runner-xpass-count runner)
                (test-runner-skip-count runner)))))

(test-begin "srfi-269-definitions")

(test-group "is"
  (let* ((log (messages (lambda () (is (= 1 1)))))
         (message (car log))
         (assertion (ref message 'assertion)))
    (test-equal "one message" 1 (length log))
    (test-equal "its keys" '(type assertion) (keys message))
    (test-eq "its type" 'runner/run-assertion (ref message 'type))
    (test-equal "the body, unevaluated" '(= 1 1) (ref assertion 'assertion/body))
    (test-equal "no context" '() (ref assertion 'assertion/context))
    (test-assert "no description" (not (assq 'assertion/description assertion)))
    (test-assert "no location" (not (assq 'assertion/location assertion)))
    (test-eq "the thunk evaluates the body" #t ((ref assertion 'assertion/body-thunk))))
  (let ((assertion (ref (car (messages (lambda () (is (memq 'b '(a b c)) "b is a member")))) 'assertion)))
    (test-equal "a description" "b is a member" (ref assertion 'assertion/description))
    (test-equal "the thunk's value" '(b c) ((ref assertion 'assertion/body-thunk))))
  (let* ((evaluated 0)
         (log (messages (lambda () (is (begin (set! evaluated (+ evaluated 1)) #t))))))
    (test-equal "the runner runs the body, not is" 0 evaluated)
    ((ref (ref (car log) 'assertion) 'assertion/body-thunk))
    ((ref (ref (car log) 'assertion) 'assertion/body-thunk))
    (test-equal "the thunk runs it each time" 2 evaluated))
  (test-equal "is returns what the runner returns" 'runner-value
              (let ((value #f))
                (messages (lambda () (set! value (is #f))))
                value))
  (test-assert "a description that is not a string is an error"
               (raises? (lambda () (messages (lambda () (is #t 'not-a-string))))))
  (test-equal "the description is evaluated once, before the body"
              '(description)
              (let ((order '()))
                (messages (lambda () (is (begin (set! order (cons 'body order)) #t)
                                         (begin (set! order (cons 'description order)) "d"))))
                order)))

(test-group "testing"
  (let ((log (messages (lambda ()
                         (testing "outer"
                           (is 1)
                           (testing "inner" (is 2))
                           (is 3))))))
    (test-equal "contexts, outermost first"
                '(("outer") ("outer" "inner") ("outer"))
                (map (lambda (m) (ref (ref m 'assertion) 'assertion/context)) log)))
  (test-equal "the values of its last body form" '(1 2)
              (call-with-values (lambda () (testing "values" (values 1 2))) list))
  (test-equal "its body may define" 42
              (testing "definitions" (define x 40) (define y 2) (+ x y)))
  (test-equal "no message of its own" '() (messages (lambda () (testing "empty" 'nothing))))
  (test-equal "its description is evaluated once" 1
              (let ((n 0))
                (messages (lambda ()
                            (testing (begin (set! n (+ n 1)) "once") (is 1) (is 2))))
                n))
  (test-equal "an is through a procedure call gets the context too" '("via")
              (let ((assert-it (lambda () (is #t))))
                (ref (ref (car (messages (lambda () (testing "via" (assert-it))))) 'assertion)
                     'assertion/context)))
  ;; The body thunk re-establishes the context: a nested is it makes, run after testing returned,
  ;; gets the same context.
  (let* ((outer (ref (car (messages (lambda () (testing "arithmetic" (is (= 7 (is (+ 3 4))))))))
                     'assertion))
         (inner (messages-with 7 (ref outer 'assertion/body-thunk))))
    (test-equal "a deferred body's nested is gets the captured context" '("arithmetic")
                (ref (ref (car inner) 'assertion) 'assertion/context)))
  (test-assert "a test inside testing is an error"
               (raises? (lambda () (messages (lambda () (testing "t" (test "x" () (is #t))))))))
  (test-assert "a suite inside testing is an error"
               (raises? (lambda () (messages (lambda () (testing "s" (suite "x"))))))))

(test-group "test"
  (let* ((log (messages (lambda () (test "addition" () (is (= 4 (+ 2 2)))))))
         (message (car log))
         (test (ref message 'test)))
    (test-equal "one message" 1 (length log))
    (test-equal "its keys" '(type test) (keys message))
    (test-eq "its type" 'runner/load-test (ref message 'type))
    (test-equal "the description" "addition" (ref test 'test/description))
    (test-equal "no metadata" '() (ref test 'test/metadata))
    (test-assert "the body procedure" (procedure? (ref test 'test/body-procedure)))
    (test-assert "no location" (not (assq 'test/location test)))
    (test-equal "the body runs when the runner calls it, with a context it ignores" '((= 4 (+ 2 2)))
                (map (lambda (m) (ref (ref m 'assertion) 'assertion/body))
                     (messages (lambda () ((ref test 'test/body-procedure) '((db . 1)))))))
    (test-assert "test is a test entity" (test? test)))
  (let ((test (ref (car (messages (lambda ()
                                    (test "with context" (ctx) (is (cdr (assq 'db ctx))))))) 'test)))
    (test-equal "the context identifier is bound to the runner's context" '(connection)
                (map (lambda (m) ((ref (ref m 'assertion) 'assertion/body-thunk)))
                     (messages (lambda () ((ref test 'test/body-procedure) '((db . connection))))))))
  (let* ((evaluated 0)
         (ctx 'outer)
         (test (ref (car (messages
                          (lambda ()
                            (test "with metadata" (ctx)
                              (metadata (begin (set! evaluated (+ evaluated 1))
                                               `((tags . (integration)) (ctx . ,ctx))))
                              (is ctx)))))
                    'test)))
    (test-equal "the metadata" '((tags . (integration)) (ctx . outer)) (ref test 'test/metadata))
    (test-equal "evaluated once, when the entity is made" 1 evaluated)
    ((ref test 'test/body-procedure) '())
    ((ref test 'test/body-procedure) '())
    (test-equal "not again when the body runs" 1 evaluated))
  (test-equal "a body may define, and may be empty" '(2 #t)
              (let ((log (messages (lambda ()
                                     (test "definitions" () (define x 1) (is (+ x 1)))
                                     (test "empty" ())))))
                (list ((ref (ref (car (messages (lambda () ((ref (ref (car log) 'test) 'test/body-procedure) '()))))
                                 'assertion)
                            'assertion/body-thunk))
                      (test? (ref (cadr log) 'test)))))
  (test-assert "a description that is not a string is an error"
               (raises? (lambda () (messages (lambda () (test 'name () (is #t)))))))
  (test-assert "metadata that is not an alist is an error"
               (raises? (lambda () (messages (lambda () (test "m" () (metadata 'tags) (is #t)))))))
  (test-equal "metadata renamed on import" '((renamed . #t))
              (ref (ref (car (messages (lambda () (test "renamed" () (info '((renamed . #t))) (is #t)))))
                        'test)
                   'test/metadata))
  (test-equal "test renamed on import" "renamed test"
              (ref (ref (car (messages (lambda () (check-test "renamed test" () (is #t))))) 'test)
                   'test/description)))

(test-group "test-loader"
  (let* ((loaded 0)
         (loader (test-loader "deferred" () (metadata '((a . 1))) (is #t))))
    (test-assert "a procedure" (procedure? loader))
    (test-equal "no message until called" '() (messages (lambda () 'nothing)))
    (let ((plain (car (messages (lambda () (loader)))))
          (with (car (messages (lambda () (loader '((b . 2))))))))
      (test-equal "called with nothing" '(type test) (keys plain))
      (test-equal "called with metadata" '(type test load/metadata) (keys with))
      (test-equal "the load metadata" '((b . 2)) (ref with 'load/metadata))
      (test-equal "the definition's metadata unchanged" '((a . 1)) (ref (ref with 'test) 'test/metadata))
      (test-eq "the same entity each time" (ref plain 'test) (ref with 'test))))
  (test-assert "load metadata that is not an alist is an error"
               (raises? (lambda () (messages (lambda () ((test-loader "x" () (is #t)) 'not-an-alist)))))))

(test-group "suite"
  (let* ((log (messages (lambda ()
                          (suite "arithmetic"
                            (test "addition" () (is (= 4 (+ 2 2))))
                            (test "multiplication" () (is (= 6 (* 2 3))))))))
         (message (car log))
         (suite (ref message 'suite)))
    (test-equal "one message" 1 (length log))
    (test-equal "its keys" '(type suite) (keys message))
    (test-eq "its type" 'runner/load-suite (ref message 'type))
    (test-equal "the description" "arithmetic" (ref suite 'suite/description))
    (test-equal "no metadata" '() (ref suite 'suite/metadata))
    (test-assert "suite is a suite entity" (suite? suite))
    (test-equal "the body thunk loads its tests" '("addition" "multiplication")
                (map (lambda (m) (ref (ref m 'test) 'test/description))
                     (messages (ref suite 'suite/body-thunk)))))
  (test-equal "with metadata" '((slow? . #t))
              (ref (ref (car (messages (lambda () (suite "slow" (metadata '((slow? . #t))) (test "t" ())))))
                        'suite)
                   'suite/metadata))
  (test-equal "nested suites" '(runner/load-suite)
              (map (lambda (m) (ref m 'type))
                   (messages (ref (ref (car (messages (lambda () (suite "outer" (suite "inner")))))
                                       'suite)
                                  'suite/body-thunk)))))

(test-group "suite-loader"
  (let* ((loader (suite-loader "unit tests" (metadata '((a . 1))) (test "one" () (is #t))))
         (plain (car (messages (lambda () (loader)))))
         (with (car (messages (lambda () (loader '((configuration . strict))))))))
    (test-assert "suite-loader? holds" (suite-loader? loader))
    (test-equal "called with nothing" '(type suite) (keys plain))
    (test-equal "called with metadata" '(type suite load/metadata) (keys with))
    (test-equal "the load metadata" '((configuration . strict)) (ref with 'load/metadata))
    (test-equal "the definition's metadata unchanged" '((a . 1)) (ref (ref with 'suite) 'suite/metadata)))
  (test-assert "an ordinary procedure is no suite loader" (not (suite-loader? (lambda args #t))))
  (test-assert "nor is a test loader" (not (suite-loader? (test-loader "t" ()))))
  (test-assert "nor a non-procedure" (not (suite-loader? 'loader)))
  (let ((all (suite-loader "all tests"
               ((suite-loader "inner" (test "t" ())) '((configuration . default))))))
    (test-equal "loaders compose" '(((configuration . default)))
                (map (lambda (m) (ref m 'load/metadata))
                     (messages (ref (ref (car (messages (lambda () (all)))) 'suite) 'suite/body-thunk))))))

(define-suite (arithmetic-tests)
  (test "addition" () (is (= 4 (+ 2 2)))))

(define-suite (tagged-tests)
  (metadata '((tags . (fast))))
  (test "subtraction" () (is (= 0 (- 2 2)))))

(test-group "define-suite"
  (test-assert "a suite loader" (suite-loader? arithmetic-tests))
  (test-equal "its description is its name" "arithmetic-tests"
              (ref (ref (car (messages (lambda () (arithmetic-tests)))) 'suite) 'suite/description))
  (test-equal "with metadata" '((tags . (fast)))
              (ref (ref (car (messages (lambda () (tagged-tests)))) 'suite) 'suite/metadata)))

(test-group "predicates"
  (test-assert "test?" (test? `((test/body-procedure . ,car) (test/description . "d"))))
  (test-assert "test? needs a description" (not (test? `((test/body-procedure . ,car)))))
  (test-assert "test? of a non-alist" (not (test? '(1 2))))
  (test-assert "suite?" (suite? `((suite/description . "d") (suite/body-thunk . ,car) (extra . 1))))
  (test-assert "suite? of a test" (not (suite? `((test/body-procedure . ,car) (test/description . "d")))))
  (test-eq "test? is a boolean" #t (test? `((test/body-procedure . ,car) (test/description . "d")))))

(test-group "current-test-runner"
  (let ((default (current-test-runner)))
    (test-assert "a procedure" (procedure? default))
    (test-equal "parameterize installs a runner for its extent" '(in out)
                (let ((seen '()))
                  (parameterize ((current-test-runner (lambda (m) (set! seen (cons 'in seen)))))
                    (is #t))
                  (list (car seen) (if (eq? (current-test-runner) default) 'out 'still-in))))
    (let ((logged '()))
      (set-default-test-runner! (lambda (m) (set! logged (cons m logged)) 'logged))
      (let ((value (is #t)))
        (set-default-test-runner! default)
        (test-equal "set-default-test-runner! sets the runner" '(logged 1) (list value (length logged)))))
    (test-eq "set back" default (current-test-runner))
    (test-assert "a runner that is no procedure is an error"
                 (raises? (lambda () (set-default-test-runner! 'runner))))))

(test-group "the default runner"
  (test-equal "an is is a SRFI 64 test, named after its body or description, in its context"
              '((("(= 1 1)" pass ()) ("described" pass ()) ("ctx: (= 1 2)" fail ())) (2 1 0 0 0))
              (results (lambda ()
                         (is (= 1 1))
                         (is #t "described")
                         (testing "ctx" (is (= 1 2))))))
  (test-equal "is returns the body's value, or #f"
              '(7 #f #f)
              (let ((returned '()))
                (results (lambda ()
                           (set! returned (list (is (+ 3 4)) (is #f) (is (car '()))))))
                returned))
  (test-equal "a nested is runs first, as a test of its own"
              '((("(+ 3 4)" pass ()) ("(= 7 (is (+ 3 4)))" pass ())) (2 0 0 0 0))
              (results (lambda () (is (= 7 (is (+ 3 4)))))))
  (test-equal "a test is a group, a suite too"
              '((("(= 4 (+ 2 2))" pass ("s" "t")) ("(= 5 (+ 2 2))" fail ("s" "t"))) (1 1 0 0 0))
              (results (lambda ()
                         (suite "s" (test "t" () (is (= 4 (+ 2 2))) (is (= 5 (+ 2 2))))))))
  (test-equal "an error that leaves a test fails one more test, and the next test runs"
              '((("(= 1 1)" pass ("broken")) ("broken" fail ("broken")) ("#t" pass ("next"))) (2 1 0 0 0))
              (results (lambda ()
                         (test "broken" () (is (= 1 1)) (car '()) (is #f))
                         (test "next" () (is #t)))))
  (test-equal "SRFI 64's test-skip and test-expect-fail apply"
              '((("skipped" skip ()) ("expected" xfail ())) (0 0 1 0 1))
              (results (lambda ()
                         (test-skip "skipped")
                         (test-expect-fail "expected")
                         (is #t "skipped")
                         (is #f "expected"))))
  (test-assert "an is in a suite outside a test is an error"
               (raises? (lambda () (results (lambda () (suite "s" (is #t)))))))
  (test-assert "also inside testing"
               (raises? (lambda () (results (lambda () (suite "s" (testing "c" (is #t))))))))
  ;; A test or a suite inside a test is an error, which the outer test reports as it reports any
  ;; error that leaves its body.
  (test-equal "a test inside a test is an error"
              '((("outer" fail ("outer"))) (0 1 0 0 0))
              (results (lambda () (test "outer" () (test "inner" ())))))
  (test-equal "a suite inside a test is an error"
              '((("outer" fail ("outer"))) (0 1 0 0 0))
              (results (lambda () (test "outer" () (suite "inner")))))
  (test-assert "a message of an unknown type is an error"
               (raises? (lambda () ((current-test-runner) '((type . runner/unknown)))))))

(test-end "srfi-269-definitions")
