;; The rest of definitions.scm's tests (its header says what they are), a program of its own as
;; the whole took more than a minute compiled at once on the executors.
(import (scheme base)
        (scheme write)
        (srfi 64)
        (srfi 269)
        (only (rename (srfi 269) (metadata info) (test check-test)) info check-test))

(include "definitions-helpers.scm")

(test-begin "srfi-269-definitions 2")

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

(test-end "srfi-269-definitions 2")
