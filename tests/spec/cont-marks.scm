;; Rule 3 with continuation marks (SRFI 226): a continuation brings back the marks of its frames,
;; as they were at the capture, each time it is re-entered; and a composable one's frames keep their
;; marks over those of the frames it is applied in.
(import (scheme base) (scheme write)
        (srfi 226 prompt) (srfi 226 continuation) (srfi 226 continuation-mark))

(define (marks) (continuation-mark-set->list #f 'k))
(define (show x) (write x) (newline))

;; Re-entered three times, from frames with other marks.
(define k #f)
(define seen '())
(define (note)
  (set! seen (cons (marks) seen)))
(define (enter n)
  (with-continuation-mark 'k 'outer
    (car (list (with-continuation-mark 'k 'inner
                 (let ((n (call/cc (lambda (c) (set! k c) n))))
                   (note)
                   (list n (marks))))))))
(let ((result (enter 0)))
  (show result)
  (if (< (car result) 3)
      (with-continuation-mark 'k 'elsewhere
        (car (list (k (+ (car result) 1)))))))
(show seen)

;; What replaces a mark after the capture isn't in the continuation.
(define set
  (with-continuation-mark 'k 1
    (let ((c (call/cc values)))
      (with-continuation-mark 'k 2
        (list (continuation-mark-set->list (continuation-marks c) 'k) (marks))))))
(show set)

;; A composable continuation, applied inside its own extent and in a frame with a mark.
(define tag (make-continuation-prompt-tag))
(define composable
  (call-with-continuation-prompt
   (lambda ()
     (with-continuation-mark 'k 'captured
       (car (list ((call-with-composable-continuation
                    (lambda (c) (abort-current-continuation tag c))
                    tag))))))
   tag
   values))
(show (with-continuation-mark 'k 'here (list (composable marks))))
(show (composable (lambda () (car (list (composable marks))))))
(show (marks))
