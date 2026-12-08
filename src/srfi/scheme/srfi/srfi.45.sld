;; SRFI 45, Primitives for Expressing Iterative Lazy Algorithms (design.md D21, class b;
;; docs/srfi.md): R7RS's promises re-exported, with delay-force renamed lazy (R7RS section 7.3's
;; reference implementation of promises is SRFI 45's). eager is SRFI 45's own: unlike R7RS's
;; make-promise, it makes a new promise even of a promise, as SRFI 45 defines (eager expression)
;; as (let ((value expression)) (delay value)).
(define-library (srfi 45)
  (import (scheme base) (scheme lazy))
  (export delay (rename delay-force lazy) force eager)
  (begin
    (define (eager value)
      (if (promise? value) (delay value) (make-promise value)))))
