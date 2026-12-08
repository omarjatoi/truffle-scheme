;; SRFI 115: every example of the SRFI's document, in its order. A `#<regexp-match>` result is
;; tested as a true one.
;; In 6 parts, examples-1.scm to examples-6.scm, so that each, compiled at once, runs well
;; within the runner's time for a file.
(import (scheme base) (scheme char) (chibi test) (srfi 14) (srfi 115))

(define-syntax test-match
  (syntax-rules ()
    ((_ expected expr) (test expected (regexp-match? expr)))))

(test-begin "srfi-115-examples-1")

;; Procedures
(test '(("not" . 1) ("or" . 1) ("be" . 2) ("to" . 2))
      (regexp-fold 'word
                   (lambda (i m str acc)
                     (let ((s (regexp-match-submatch m 0)))
                       (cond ((assoc s acc)
                              => (lambda (x) (set-cdr! x (+ 1 (cdr x))) acc))
                             (else `((,s . 1) ,@acc)))))
                   '()
                   "to be or not to be"))
(test '("192" "168" "0" "1") (regexp-extract '(+ numeric) "192.168.0.1"))
(test '("" "fee" "fi" "fo" "fum" "") (regexp-split '(+ space) " fee fi  fo\tfum\n"))
(test '("a" "" "b" "") (regexp-split '(",;") "a,,b,"))
(test '("abc" "def" "ghi" "") (regexp-split '(* digit) "abc123def456ghi789"))
(test '("") (regexp-partition '(+ (or space punct)) ""))
(test '("Hello" ", " "world" "!\n") (regexp-partition '(+ (or space punct)) "Hello, world!\n"))
(test '("" "¿" "Dónde" " " "Estás" "?") (regexp-partition '(+ (or space punct)) "¿Dónde Estás?"))
(test '("abc" "123" "def" "456" "ghi" "789") (regexp-partition '(* digit) "abc123def456ghi789"))

(test-end "srfi-115-examples-1")
