(import (scheme base) (scheme write) (srfi 86))

;; SRFI 86: alet's and alet*'s bodies are the bodies of procedures called in tail position, a mu
;; calls its procedure in tail position, and a named alet's call of itself is a tail call
;; (rule 5). A quarter of a million iterations of each, under a heap a frame kept per iteration
;; would overflow.
(define (through-alet n acc)
  (if (= n 0)
      acc
      (alet ((m (- n 1)) (a b (mu acc 1)))
        (through-alet m (+ a b)))))

(define (through-alet* n acc)
  (if (= n 0)
      acc
      (alet* (((m) (- n 1)) ((values a b) (values acc 1)) (c (+ a b)))
        (through-alet* m c))))

(define (through-mu n acc)
  (if (= n 0)
      acc
      ((mu (- n 1) (+ acc 1)) through-mu)))

(define (through-named-alet n)
  (alet loop ((i n) (acc b (mu 0 1)))
    (if (= i 0) acc (loop (- i 1) (+ acc b) b))))

(display (+ (through-alet 250000 0) (through-alet* 250000 0) (through-mu 250000 0)
            (through-named-alet 250000)))
(newline)
