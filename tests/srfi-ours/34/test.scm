;; SRFI 34, Exception Handling for Programs (plan.md M15-05): with-exception-handler, guard and
;; raise, which (srfi 34) exports, from the SRFI's examples, imported beside (scheme base), whose
;; bindings it re-exports. Each example's result and what it prints, as a list.
(import (scheme base) (scheme write) (srfi 34) (prefix (srfi exception-handling) s34:)
        (chibi test))

(test-begin "srfi-34")

(define (with-output thunk)
  (let ((out (open-output-string)))
    (let ((result (parameterize ((current-output-port out)) (thunk))))
      (list result (get-output-string out)))))

;; The SRFI's examples, but the one whose handler returns from raise, which "behaves in an
;; unspecified way".
(test '(exception "condition: an-error\n")
      (with-output
       (lambda ()
         (call-with-current-continuation
          (lambda (k)
            (with-exception-handler (lambda (x)
                                      (display "condition: ")
                                      (write x)
                                      (newline)
                                      (k 'exception))
              (lambda ()
                (+ 1 (raise 'an-error)))))))))

(test '(exception "condition: an-error\n")
      (with-output
       (lambda ()
         (guard (condition
                 (else
                  (display "condition: ")
                  (write condition)
                  (newline)
                  'exception))
           (+ 1 (raise 'an-error))))))

(test '(dont-care "something went wrong\n")
      (with-output
       (lambda ()
         (guard (condition
                 (else
                  (display "something went wrong")
                  (newline)
                  'dont-care))
           (+ 1 (raise 'an-error))))))

(define (reraised n)
  (with-output
   (lambda ()
     (call-with-current-continuation
      (lambda (k)
        (with-exception-handler (lambda (x)
                                  (display "reraised ") (write x) (newline)
                                  (k 'zero))
          (lambda ()
            (guard (condition
                    ((positive? condition) 'positive)
                    ((negative? condition) 'negative))
              (raise n)))))))))

(test '(positive "") (reraised 1))
(test '(negative "") (reraised -1))
(test '(zero "reraised 0\n") (reraised 0))

(test 42
      (guard (condition
              ((assq 'a condition) => cdr)
              ((assq 'b condition)))
        (raise (list (cons 'a 42)))))

(test '(b . 23)
      (guard (condition
              ((assq 'a condition) => cdr)
              ((assq 'b condition)))
        (raise (list (cons 'b 23)))))

;; A handler runs with the outer handlers installed, and guard's body's values pass through.
(test 'outer
      (guard (e (#t e))
        (with-exception-handler
         (lambda (x) (raise 'outer))
         (lambda () (raise 'inner)))))
(test '(1 2) (call-with-values (lambda () (guard (e (#t 0)) (values 1 2))) list))

(test #t (eq? raise s34:raise))
(test #t (eq? with-exception-handler s34:with-exception-handler))

(test-end)
