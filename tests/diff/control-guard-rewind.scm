;; guard's clauses run in the guard's dynamic environment (R7RS §4.2.7), also when its body raises
;; below a non-tail call: the after-thunks the raise skips run first, and parameters set inside
;; them are restored.
(import (scheme base) (scheme write))

(define trace '())
(define (note x) (set! trace (cons x trace)))
(define (show) (write (reverse trace)) (newline) (set! trace '()))
(define (g thunk) (dynamic-wind (lambda () (note 'in)) thunk (lambda () (note 'out))))

(guard (e (#t (note (list 'caught e)))) (g (lambda () (raise 'tail))))
(show)
(guard (e (#t (note (list 'caught e)))) (list (g (lambda () (raise 'non-tail)))))
(show)
(guard (e ((error-object? e) (note (error-object-message e))))
  (let ((v (g (lambda () (+ 1 (error "inside a let"))))))
    (note v)))
(show)
(define (run thunk)
  (guard (e (else (note 'caught) 'caught))
    (let ((v (thunk))) (list 'value v))))
(write (run (lambda () (g (lambda () (+ 1 (raise 'deep)))))))
(newline)
(show)

(define p (make-parameter 1))
(define (with v thunk)
  (let ((saved (p)))
    (dynamic-wind (lambda () (p v)) thunk (lambda () (p saved)))))
(write (guard (e (#t (list 'caught (p))))
         (list (with 7 (lambda () (raise 'x))))))
(newline)
(write (p))
(newline)

;; Nested guards: the inner one matches nothing, the outer one sees every after-thunk run.
(guard (e (#t (note (list 'outer e))))
  (g (lambda ()
       (list (guard (e ((string? e) (note 'inner)))
               (list (g (lambda () (raise 'nested)))))))))
(show)
