;; M15-05: SRFI 39's parameter objects, re-exported from (scheme base), against chibi's (srfi 39),
;; with the SRFI's examples: a parameter called with a value sets it through its converter.
(import (scheme base) (scheme write) (srfi 39))

(define (with-output-to-string thunk)
  (let ((out (open-output-string)))
    (parameterize ((current-output-port out)) (thunk))
    (get-output-string out)))

(define radix (make-parameter 10))
(define write-shared
  (make-parameter
   #f
   (lambda (x)
     (if (boolean? x)
         x
         (error "only booleans are accepted by write-shared")))))
(define prompt
  (make-parameter
   123
   (lambda (x)
     (if (string? x)
         x
         (with-output-to-string (lambda () (write x)))))))

(write (radix))
(newline)
(radix 2)
(write (radix))
(newline)
(write (guard (e ((error-object? e) (error-object-message e))) (write-shared 0)))
(newline)
(write (prompt))
(newline)
(prompt ">")
(write (prompt))
(newline)
(prompt 45)
(write (prompt))
(newline)

(define (f n) (number->string n (radix)))
(write (list (parameterize ((radix 16)) (radix)) (radix) (f 10)
             (parameterize ((radix 8)) (f 10))
             (parameterize ((radix 8) (prompt (f 10))) (prompt))))
(newline)
(write (list (parameterize ((prompt 1)) (prompt 5) (prompt)) (prompt)))
(newline)
