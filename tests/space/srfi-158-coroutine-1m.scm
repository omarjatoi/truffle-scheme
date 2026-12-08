(import (scheme base) (scheme write) (srfi 158))

;; SRFI 158: a coroutine generator of a million values runs in constant space (plan.md M15-28,
;; AGENTS.md rule 5). Each value captures two continuations, the producer's at its yield and the
;; consumer's at its call; neither may keep what the ones before it held. The producer's loop
;; yields, then goes round in tail position; the consumer calls the generator from a procedure
;; that calls it in tail position, in a loop of its own, and generator-fold drives a second one.
(define (count-to n)
  (make-coroutine-generator
   (lambda (yield)
     (let loop ((i 0))
       (when (< i n)
         (yield i)
         (loop (+ i 1)))))))

(define (pull g) (g))

(define (count g)
  (let loop ((n 0))
    (if (eof-object? (pull g))
        n
        (loop (+ n 1)))))

(display (+ (count (count-to 1000000))
            (generator-fold (lambda (v n) (+ n 1)) 0 (count-to 1000000))))
(newline)
