;; The SRFI 269 document's examples that stand alone (ours), at top level, run by the default
;; runner: each top-level test or suite is a SRFI 64 group of its own, which reports its
;; assertions. Where an example needs what the document leaves out (a database, greet), it uses a
;; stand-in, said so below.
(import (scheme base) (scheme char) (srfi 269))

;;; is

(test "atomic values" ()
  (is #t)
  (is 42))

(test "a variable" ()
  (let ((x "hello"))
    (is x)))

(test "procedure applications" ()
  (is (= 4 (+ 2 2)))
  (is (even? 14)))

;;; testing

(test "nested assertions" ()
  (testing "arithmetic"
    (is (= 7 (is (+ 3 4))))))

;; permissions stands in for the document's (user-permissions db user project).
(test "permission inheritance" ()
  (define permissions '(project/admin project/write))
  (testing "administrator"
    (testing "inherited project permissions"
      (is (member 'project/write permissions)))))

;;; test

(test "addition works" ()
  (is (= 4 (+ 2 2))))

(test "string operations" ()
  (is (string=? "HELLO" (string-upcase "hello")))
  (is (= 5 (string-length "hello"))))

;; The default runner's context is empty, standing in for one with a database.
(test "database round-trip" (ctx)
  (metadata
   `((tags . (integration))
     (timeout . 30)))
  (is (null? ctx)))

(test "list reversal" ()
  (define xs '(1 2 3))
  (is (equal? '(3 2 1) (reverse xs))))

;;; suite

(suite "arithmetic"
  (test "addition" ()
    (is (= 4 (+ 2 2))))
  (test "multiplication" ()
    (is (= 6 (* 2 3)))))

(suite "strings"
  (suite "case conversion"
    (test "upcase" ()
      (is (string=? "HELLO" (string-upcase "hello"))))
    (test "downcase" ()
      (is (string=? "hello" (string-downcase "HELLO"))))))

(suite "integration tests"
  (metadata
   `((tags . (integration))
     (slow? . #t)))
  (test "end-to-end round trip" ()
    (is (equal? '(1 2 3) (list 1 2 3)))))

;;; suite-loader

(define my-unit-tests
  (suite-loader "unit tests"
    (test "one" () (is #t))
    (test "two" () (is (= 2 (+ 1 1))))))

(define all-tests
  (suite-loader "all tests"
    (my-unit-tests '((configuration . default)))
    (my-unit-tests '((configuration . strict)))))

(all-tests)

;;; define-suite

(define-suite (arithmetic-tests)
  (test "addition" ()
    (is (= 4 (+ 2 2))))
  (test "subtraction" ()
    (is (= 0 (- 2 2)))))

(arithmetic-tests)

;;; At top level

(is (= 1 1))

(testing "parser smoke check"
  (is (string? "sample")))
