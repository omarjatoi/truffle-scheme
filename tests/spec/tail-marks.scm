;; limits: -Xss256k -Xmx64m
;; Rule 5 with continuation marks (SRFI 226): a tail loop that sets a mark in every iteration keeps
;; one marked frame, whether it calls itself, another procedure or a continuation.
(import (scheme base) (scheme write)
        (srfi 226 prompt) (srfi 226 continuation) (srfi 226 continuation-mark))

(define (marks) (continuation-mark-set->list #f 'n))
(define (show x) (write x) (newline))

;; One key, replaced in every iteration.
(define (count n)
  (if (= n 0) (marks) (with-continuation-mark 'n n (count (- n 1)))))
(show (count 1000000))

;; Two procedures, two keys, on one frame.
(define (even n)
  (if (= n 0)
      (continuation-mark-set->list* #f '(n m))
      (with-continuation-mark 'n n (odd (- n 1)))))
(define (odd n) (with-continuation-mark 'm n (even (- n 1))))
(show (even 1000000))

;; The mark read back in tail position in every iteration.
(define (sum n)
  (with-continuation-mark 'n (if (= n 0) 0 1)
    (call-with-immediate-continuation-mark 'n
      (lambda (one) (if (= one 0) (marks) (sum (- n one)))))))
(show (sum 1000000))

;; The body of a prompt is a frame of its own, which its tail calls keep.
(show (with-continuation-mark 'n 'outside
        (car (list (call-with-continuation-prompt
                    (lambda () (count 1000000))
                    (make-continuation-prompt-tag))))))
