;; SRFI 6, Basic String Ports (plan.md M15-05): every name (srfi 6) exports, from the SRFI's
;; examples, and the library imported beside (scheme base), whose bindings it re-exports.
(import (scheme base) (scheme read) (scheme write) (srfi 6) (prefix (srfi basic-string-ports) s6:)
        (chibi test))

(test-begin "srfi-6")

;; The SRFI's examples.
(define p (open-input-string "(a . (b . (c . ()))) 34"))
(test #t (input-port? p))
(test '(a b c) (read p))
(test 34 (read p))
(test #t (eof-object? (peek-char p)))

(test "a(b c)"
      (let ((q (open-output-string))
            (x '(a b c)))
        (write (car x) q)
        (write (cdr x) q)
        (get-output-string q)))

;; get-output-string returns what has been written so far, and the port goes on.
(test '("ab" "abcd")
      (let* ((q (open-output-string))
             (first (begin (write-string "ab" q) (get-output-string q))))
        (write-string "cd" q)
        (list first (get-output-string q))))
(test #\x (read-char (open-input-string "xyz")))
(test #t (eof-object? (read-char (open-input-string ""))))

;; R7RS's bindings.
(test #t (eq? open-input-string s6:open-input-string))
(test #t (eq? open-output-string s6:open-output-string))
(test #t (eq? get-output-string s6:get-output-string))

(test-end)
