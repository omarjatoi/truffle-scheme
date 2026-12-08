;; M15-05: SRFI 23's error, re-exported from (scheme base), against chibi's (srfi 23).
(import (scheme base) (scheme write) (srfi 23))

(define (caught thunk)
  (guard (e ((error-object? e) (list 'error (error-object-message e) (error-object-irritants e))))
    (thunk)))

(write (caught (lambda () (error "something went wrong"))))
(newline)
(write (caught (lambda () (error "bad thing" 1 '(two) "three" #\4))))
(newline)
(write (caught (lambda () (error "stop" 42) 'not-reached)))
(newline)
