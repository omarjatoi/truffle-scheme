;;; SPDX-License-Identifier: MIT

;; Copyright (c) 2005, 2006, 2007, 2012, 2013 Per Bothner
;; Added "full" support for Chicken, Gauche, Guile and SISC.
;;   Alex Shinn, Copyright (c) 2005.
;; Modified for Scheme Spheres by Álvaro Castro-Castilla, Copyright (c) 2012.
;; Support for Guile 2 by Mark H Weaver <mhw@netris.org>, Copyright (c) 2014.
;; Refactored by Taylan Ulrich Bayırlı/Kammer, Copyright (c) 2014, 2015.
;;
;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without
;; restriction, including without limitation the rights to use, copy,
;; modify, merge, publish, distribute, sublicense, and/or sell copies
;; of the Software, and to permit persons to whom the Software is
;; furnished to do so, subject to the following conditions:
;;
;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.
;;
;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
;; BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
;; ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
;; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

;;; Changed for truffle-scheme (src/srfi/scheme/srfi/srfi.64.sld says how the files fit): from
;;; Taylan Kammer's contrib/taylan.kammer/64/test-runner-simple.body.scm in the SRFI 64
;;; repository, with what it prints in the form of Per Bothner's sample, which chibi-scheme's
;;; SRFI 64 prints too and the SRFI test runner reads (tests/srfi-ours/README.md, "Counting"):
;;; "%%%% Starting test NAME" when the outermost group begins; "FAIL NAME" or "XPASS NAME" for a
;;; test that fails or passes unexpectedly, then indented lines of what it knows of the test; and
;;; at the end, a "# of ..." line for each kind of result that some test had. It writes no log
;;; file, and uses display and write rather than SRFI 48's format.

;;; Helpers

(define (string-join strings delimiter)
  (if (null? strings)
      ""
      (let loop ((result (car strings))
                 (rest (cdr strings)))
        (if (null? rest)
            result
            (loop (string-append result delimiter (car rest))
                  (cdr rest))))))

(define (print . items)
  (for-each display items)
  (newline))

(define (written value)
  (let ((port (open-output-string)))
    (write value port)
    (get-output-string port)))

(define (raised value)
  (if (error-object? value)
      (string-join (cons (error-object-message value)
                         (map written (error-object-irritants value)))
                   " ")
      (written value)))

;;; Main

(define (test-runner-simple)
  (let ((runner (test-runner-null)))
    (test-runner-reset runner)
    (test-runner-on-group-begin!     runner test-on-group-begin-simple)
    (test-runner-on-group-end!       runner test-on-group-end-simple)
    (test-runner-on-final!           runner test-on-final-simple)
    (test-runner-on-test-begin!      runner test-on-test-begin-simple)
    (test-runner-on-test-end!        runner test-on-test-end-simple)
    (test-runner-on-bad-count!       runner test-on-bad-count-simple)
    (test-runner-on-bad-end-name!    runner test-on-bad-end-name-simple)
    runner))

(when (not (test-runner-factory))
  (test-runner-factory test-runner-simple))

(define (test-on-group-begin-simple runner name count)
  (when (null? (test-runner-group-stack runner))
    (print "%%%% Starting test " name)))

(define (test-on-group-end-simple runner)
  (values))

(define (test-on-final-simple runner)
  (define (report count label)
    (when (> count 0)
      (print label count)))
  (report (test-runner-pass-count runner)  "# of expected passes      ")
  (report (test-runner-xfail-count runner) "# of expected failures    ")
  (report (test-runner-xpass-count runner) "# of unexpected successes ")
  (report (test-runner-fail-count runner)  "# of unexpected failures  ")
  (report (test-runner-skip-count runner)  "# of skipped tests        "))

(define (test-on-test-begin-simple runner)
  (values))

(define (test-on-test-end-simple runner)
  (let ((result-kind (test-result-kind runner))
        (name (test-runner-test-name runner)))
    (when (memq result-kind '(fail xpass))
      (let* ((nil (cons #f #f))
             (file (test-result-ref runner 'source-file))
             (line (test-result-ref runner 'source-line))
             (group (test-runner-group-path runner))
             (expression (test-result-ref runner 'source-form nil))
             (expected-value (test-result-ref runner 'expected-value nil))
             (actual-value (test-result-ref runner 'actual-value nil))
             (expected-error (test-result-ref runner 'expected-error nil))
             (actual-error (test-result-ref runner 'actual-error nil)))
        (define (detail label value show)
          (unless (eq? value nil)
            (print "  " label (show value))))
        (print (if (or file line)
                   (string-append (if file (written file) "") ":"
                                  (if line (written line) "") ": ")
                   "")
               (if (eq? result-kind 'xpass) "XPASS" "FAIL")
               (if (string=? name "") "" (string-append " " name)))
        (unless (null? group)
          (print "  group: " (string-join group " / ")))
        (detail "form: " expression written)
        (detail "expected value: " expected-value written)
        (detail "expected error: " expected-error written)
        (if (eq? actual-error nil)
            (detail "returned value: " actual-value written)
            (detail "raised: " actual-error raised))))))

(define (test-on-bad-count-simple runner count expected-count)
  (print "*** Total number of tests was " count " but should be " expected-count ". ***")
  (print "*** Discrepancy indicates testsuite error or exceptions. ***"))

(define (test-on-bad-end-name-simple runner begin-name end-name)
  (error "test-end's suite name does not match its test-begin's" end-name begin-name))

;;; test-runner-simple.scm ends here
