;; SRFI 27's random sources (plan.md M15-35; design.md D21, "Random sources"), beyond what the
;; sample's conftest.scm checks: MRG32k3a's first values from the sample's initial state, the same
;; as the sample implementation's (reference/mrg32k3a-a.scm over reference/mrg32k3a.scm, run under
;; chibi-scheme: its integers; its reals as IEEE arithmetic computes the sample's formula, which
;; chibi doesn't quite, as it reads the sample's constant 1/(m1 + 1) an ulp off); what its
;; check-mrg32k3a checks, with 10^5 reals for its 10^7; a state read and set back, also through
;; write and read; the errors; an exact unit; randomize!; and a continuation re-entered between
;; two draws, which draws the source's next value (the source is a heap object, shared by the
;; frames a resume copies).
(import (scheme base) (scheme read) (scheme write) (srfi 64) (srfi 27))

(test-begin "srfi-27-mrg32k3a")

(define initial-state
  '(lecuyer-mrg32k3a 1062452522 2961816100 342112271 2854655037 3321940838 3542344109))

(define (draw rand n . args)
  (let loop ((i 0) (acc '()))
    (if (= i n)
        (reverse acc)
        (loop (+ i 1) (cons (apply rand args) acc)))))

(test-group "the sample's values"
  (test-equal "default-random-source's initial state" initial-state
    (random-source-state-ref default-random-source))
  (test-equal "make-random-source's" initial-state (random-source-state-ref (make-random-source)))
  (test-equal "random-integer"
    '(857595 287711 734388 816388 334568 13866 792372 115392 207566 782660)
    (draw random-integer 10 1000000))
  (test-equal "the state after ten"
    '(lecuyer-mrg32k3a 345481396 673113417 3081436279 1279703108 4076790657 2585942386)
    (random-source-state-ref default-random-source))
  (let ((rand (random-source-make-reals (make-random-source))))
    (test-equal "reals"
      '(0.8574025375628211 0.2876463473845367 0.7342236104231586 0.8162050798467028
        0.33449296573515447)
      (draw rand 5)))
  (let ((rand (random-source-make-integers (make-random-source))))
    (test-equal "integers below m1, unreduced" '(3682515679 1235431594 3153466241)
      (draw rand 3 4294967087)))
  (let ((s (make-random-source)))
    (random-source-state-set! s '(lecuyer-mrg32k3a 12345 12345 12345 12345 12345 12345))
    (test-equal "reals from a state set" '(0.1270111222794078 0.3185275656296252 0.3091860158161007)
      (draw (random-source-make-reals s) 3))))

;; The sample's check-mrg32k3a.
(test-group "check-mrg32k3a"
  (let ((s (make-random-source)))
    (random-source-state-set! s '(lecuyer-mrg32k3a 1 0 0 1 0 0))
    (draw (random-source-make-reals s) 16)
    (test-equal "A^16 of (1 0 0 1 0 0) is the initial state" initial-state
      (random-source-state-ref s)))
  (let ((s (make-random-source)))
    (random-source-pseudo-randomize! s 1 2)
    (test-equal "pseudo-randomize! 1 2"
      '(lecuyer-mrg32k3a 1250826159 3004357423 431373563 3322526864 623307378 2983662421)
      (random-source-state-ref s))
    (random-source-pseudo-randomize! s 3 5)
    (test-equal "pseudo-randomize! 3 5"
      '(lecuyer-mrg32k3a 1842591941 1063921501 1051457941 1116536319 2114131569 3669389512)
      (random-source-state-ref s))
    (random-source-pseudo-randomize! s 0 0)
    (test-equal "pseudo-randomize! 0 0 is the initial state" initial-state
      (random-source-state-ref s)))
  (let ((stream (lambda (i j)
                  (let ((s (make-random-source)))
                    (random-source-pseudo-randomize! s i j)
                    (draw (random-source-make-integers s) 20 1000000)))))
    (test-equal "pseudo-randomize! with the same indices, the same stream" (stream 2 3) (stream 2 3))
    (test-assert "(i, j) and (j, i), two streams" (not (equal? (stream 2 3) (stream 3 2))))
    (test-assert "(0, 1) and (1, 0)" (not (equal? (stream 0 1) (stream 1 0)))))
  (test-equal "every new source, the same stream"
    (draw (random-source-make-integers (make-random-source)) 50 1000)
    (draw (random-source-make-integers (make-random-source)) 50 1000))
  (let ((s (make-random-source)))
    (random-source-state-set! s '(lecuyer-mrg32k3a 12345 12345 12345 12345 12345 12345))
    (let ((rand (random-source-make-reals s)))
      (test-approximate "the sum of 10^5 reals" 49977.661986988605
        (let loop ((k 0) (x 0.0))
          (if (= k 100000) x (loop (+ k 1) (+ x (rand)))))
        1e-6))))

(test-group "state"
  (let* ((s (make-random-source))
         (rand (random-source-make-integers s)))
    (draw rand 7 100)
    (let* ((state (random-source-state-ref s))
           (vals (draw rand 20 1000)))
      (random-source-state-set! s state)
      (test-equal "read and set back, the same values again" vals (draw rand 20 1000))
      (let ((other (make-random-source)))
        (random-source-state-set! other state)
        (test-equal "on another source" vals (draw (random-source-make-integers other) 20 1000)))
      (let ((written (let ((port (open-output-string)))
                       (write state port)
                       (get-output-string port))))
        (random-source-state-set! s (read (open-input-string written)))
        (test-equal "through write and read" vals (draw rand 20 1000)))
      (test-assert "a fresh list each time"
        (not (eq? (random-source-state-ref s) (random-source-state-ref s))))
      (let ((state (random-source-state-ref s)))
        (set-car! (cdr state) 1)
        (test-assert "which the source doesn't share"
          (not (equal? state (random-source-state-ref s)))))))
  (let* ((s (make-random-source))
         (ints (random-source-make-integers s))
         (more (random-source-make-integers s))
         (reals (random-source-make-reals s)))
    (ints 10) (more 10) (reals)
    (let ((t (make-random-source)))
      (random-source-state-set! t (random-source-state-ref s))
      (test-equal "a source's procedures share its state" (draw ints 5 10)
        (draw (random-source-make-integers t) 5 10)))))

(test-group "the type"
  (let ((s (make-random-source)))
    (test-assert (random-source? s))
    (test-assert (random-source? default-random-source))
    (test-assert (not (or (vector? s) (pair? s) (procedure? s) (string? s))))
    (test-assert (not (random-source? (vector 1 2 3 4 5 6))))
    (test-assert (not (random-source? (random-source-state-ref s))))
    (test-assert (equal? s s))
    (test-assert "equal? only to itself" (not (equal? s (make-random-source))))))

(test-group "ranges"
  (test-assert (exact-integer? (random-integer 10)))
  (test-eqv 0 (random-integer 1))
  (test-assert "every value below 3 drawn"
    (let ((seen (make-vector 3 #f)))
      (do ((i 0 (+ i 1))) ((= i 300)) (vector-set! seen (random-integer 3) #t))
      (equal? seen #(#t #t #t))))
  (test-assert "2^100"
    (let loop ((i 0))
      (or (= i 50)
          (let ((x (random-integer (expt 2 100))))
            (and (exact-integer? x) (<= 0 x) (< x (expt 2 100)) (loop (+ i 1)))))))
  (test-assert "a large range is covered"
    (> (apply max (draw random-integer 50 (expt 2 100))) (expt 2 98)))
  (test-assert "reals in (0, 1)"
    (let loop ((i 0))
      (or (= i 1000)
          (let ((x (random-real)))
            (and (inexact? x) (< 0 x 1) (loop (+ i 1))))))))

(test-group "units"
  (let ((rand (random-source-make-reals (make-random-source) 1/1000)))
    (test-equal "an exact unit, exact rationals: random-real's, exact"
      (list (/ 3682515680 4294967088) (/ 1235431595 4294967088))
      (draw rand 2))
    (test-assert (exact? (rand))))
  (let ((rand (random-source-make-reals (make-random-source) 1/100000000000000000000)))
    (test-assert "finer than 1/m1, exact"
      (let loop ((i 0))
        (or (= i 100)
            (let ((x (rand)))
              (and (exact? x) (< 0 x 1) (loop (+ i 1))))))))
  (let ((rand (random-source-make-reals (make-random-source) 1e-20)))
    (test-assert "finer than 1/m1, inexact"
      (let loop ((i 0))
        (or (= i 100)
            (let ((x (rand)))
              (and (inexact? x) (< 0 x 1) (loop (+ i 1))))))))
  (let ((rand (random-source-make-reals (make-random-source) 0.5)))
    (test-equal "a coarse inexact unit, random-real's" '(0.8574025375628211) (draw rand 1))))

(test-group "randomize!"
  (let ((s (make-random-source))
        (t (make-random-source)))
    (random-source-randomize! s)
    (random-source-randomize! t)
    (test-assert "a new state" (not (equal? initial-state (random-source-state-ref s))))
    (test-assert "each its own" (not (equal? (random-source-state-ref s) (random-source-state-ref t))))
    (let* ((state (random-source-state-ref s))
           (vals (draw (random-source-make-integers s) 5 1000)))
      (random-source-state-set! s state)
      (test-equal "a state that can be set back" vals (draw (random-source-make-integers s) 5 1000)))))

(test-group "errors"
  (let ((s (make-random-source)))
    (test-error (random-integer 0))
    (test-error (random-integer -1))
    (test-error (random-integer 1.5))
    (test-error (random-integer 'a))
    (test-error (random-source-make-reals s 0))
    (test-error (random-source-make-reals s 1))
    (test-error (random-source-make-reals s 'a))
    (test-error (random-source-make-reals s 0.1 0.2))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 1 2 3 4 5)))
    (test-error (random-source-state-set! s '(other 1 2 3 4 5 6)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 0 0 0 1 2 3)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 1 2 3 0 0 0)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 4294967087 0 0 1 0 0)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 1 0 0 4294944443 0 0)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a -1 0 0 1 0 0)))
    (test-error (random-source-state-set! s '(lecuyer-mrg32k3a 1.0 0 0 1 0 0)))
    (test-error (random-source-pseudo-randomize! s -1 0))
    (test-error (random-source-pseudo-randomize! s 0 1.5))
    (test-equal "an error leaves the state" initial-state (random-source-state-ref s))
    (test-error (random-source-state-ref 'not-a-source))
    (test-error (random-source-make-integers (vector 1 2 3 4 5 6)))
    (test-equal "random-source-state-ref: argument 1 is not a random source"
      (guard (e ((error-object? e) (error-object-message e)))
        (random-source-state-ref 'not-a-source)))))

;; A continuation captured between two draws, re-entered: the source has moved on, so the draw
;; after the capture gives the next value, not the one it gave the first time.
(test-group "continuations"
  (let* ((s (make-random-source))
         (rand (random-source-make-integers s))
         (k #f)
         (drawn '()))
    (let ((first (rand 1000000)))
      (call/cc (lambda (c) (set! k c)))
      (set! drawn (cons (rand 1000000) drawn))
      (when (< (length drawn) 3)
        (k #f))
      (test-eqv "before the capture" 857595 first)
      (test-equal "each re-entry draws the next" '(287711 734388 816388) (reverse drawn)))))

(test-end "srfi-27-mrg32k3a")
