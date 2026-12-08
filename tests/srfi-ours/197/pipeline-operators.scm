;; SRFI 197's own tests, tests/srfi/197/test.scm, run against (srfi 197). Upstream's programs
;; (test-r7rs.scm, test-r6rs.scm) include the sample, then the file, which includes its own
;; srfi-64-minimal.scm: a test-equal that prints PASS or FAIL, and a test-end that exits. So this
;; reads the file as data, leaves out that include, and evaluates the rest as one body (design.md
;; D14) in an environment of (scheme base), (srfi 197) and SRFI 64, whose test-begin, test-equal
;; and test-end take the same arguments: 33 tests, each counted. The vendored file is unedited
;; (tests/srfi/README.md).
(import (scheme base) (scheme eval) (scheme file) (scheme read))

(define (minimal-srfi-64? form)
  (and (pair? form) (eq? (car form) 'include)))

(define (tests file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (cond ((eof-object? form) (reverse forms))
                ((minimal-srfi-64? form) (loop forms))
                (else (loop (cons form forms)))))))))

(eval `(let () ,@(tests "test.scm") #t)
      (environment '(scheme base) '(srfi 197) '(srfi 64)))
