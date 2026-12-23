;; SRFI 226's tail calls (design.md D4, "SRFI 226 and 248"; AGENTS.md rule 5), a million of each: a
;; composable continuation applied in tail position (a generator's loop: each step resumes the last
;; one's), a prompt's handler, called in the prompt's place, and the receivers of both captures.
(import (scheme base) (scheme write) (srfi 226 prompt) (srfi 226 continuation) (srfi 226 shift-reset))

(define n 1000000)
(define tag (make-continuation-prompt-tag))

(define (generate)
  (reset (let loop ((i 0))
           (if (< i n) (begin (shift k (cons i k)) (loop (+ i 1))) '()))))
(define (count-steps step total)
  (if (null? step) total (count-steps ((cdr step) #f) (+ total 1))))

(define (aborts i)
  (call-with-continuation-prompt
   (lambda () (abort-current-continuation tag i))
   tag
   (lambda (i) (if (= i 0) 'aborted (aborts (- i 1))))))

(define (captures i)
  (if (= i 0)
      'captured
      (call-with-composable-continuation
       (lambda (k) (call-with-non-composable-continuation (lambda (k) (captures (- i 1))))))))

(display (count-steps (generate) 0))
(display ",")
(display (aborts n))
(display ",")
(display (captures n))
(newline)
