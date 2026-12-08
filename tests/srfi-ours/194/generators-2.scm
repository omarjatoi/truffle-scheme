;; More of generators.scm's tests (its header says what they are; generators-3.scm has the last),
;; a program of its own as the whole took more than a minute compiled at once on the executors.
(import (scheme base) (scheme complex) (scheme cxr) (scheme inexact) (srfi 27) (srfi 64) (srfi 158) (srfi 194))

(include "generators-helpers.scm")

(test-begin "srfi-194-generators 2")

(test-group "uniform reals and complex numbers"
  (with-random-source (source-at 12 0)
    (lambda ()
      ;; The document's uniform-100, and its generate-from-0-below-1.
      (let ((values (draws (make-random-real-generator 0 100))))
        (test-assert "inexact reals in [0, 100]"
          (every-of (lambda (x) (and (real? x) (inexact? x) (<= 0 x 100))) values)))
      (test-assert "below 1"
        (every-of (lambda (x) (and (<= 0 x) (< x 1)))
                  (draws (gfilter (lambda (r) (not (= r 1.0))) (make-random-real-generator 0.0 1.0)))))
      (test-assert "negative bounds"
        (every-of (lambda (x) (<= -3.5 x -1.25)) (draws (make-random-real-generator -3.5 -1.25))))
      ;; [truffle-scheme] Both bounds are inclusive: equal ones are one number, not an empty
      ;; interval.
      (test-equal "equal bounds" '(2.0 2.0 2.0) (generator->list (make-random-real-generator 2 2) 3))
      (test-assert "rectangular"
        (every-of (lambda (z) (and (<= -1 (real-part z) 1) (<= 10 (imag-part z) 20)))
                  (draws (make-random-rectangular-generator -1 1 10 20))))
      (test-assert "rectangular, a segment"
        (every-of (lambda (z) (and (= (real-part z) 3.0) (<= 0 (imag-part z) 1)))
                  (draws (make-random-rectangular-generator 3 3 0 1))))
      (let ((close (lambda (lo hi) (lambda (x) (<= (- lo 1e-9) x (+ hi 1e-9))))))
        (test-assert "polar: a disk"
          (every-of (lambda (z) ((close 0 2) (magnitude z)))
                    (draws (make-random-polar-generator 0 2))))
        (test-assert "polar: an annulus about an origin"
          (every-of (lambda (z) ((close 1 2) (magnitude (- z 3+4i))))
                    (draws (make-random-polar-generator 3+4i 1 2))))
        (test-assert "polar: a sector"
          (every-of (lambda (z) (and ((close 1 2) (magnitude z)) ((close 0.5 1) (angle z))))
                    (draws (make-random-polar-generator 1 2 0.5 1))))
        (test-assert "polar: a sector about an origin"
          (every-of (lambda (z) (and ((close 0.5 1) (magnitude (- z -1+1i)))
                                     ((close -1 0) (angle (- z -1+1i)))))
                    (draws (make-random-polar-generator -1+1i 0.5 1 -1 0))))
        ;; [truffle-scheme] A circle, and a ray.
        (test-assert "polar: a circle"
          (every-of (lambda (z) ((close 2 2) (magnitude z)))
                    (draws (make-random-polar-generator 2 2))))
        (test-assert "polar: a ray"
          (every-of (lambda (z) (and ((close 1 2) (magnitude z)) ((close 0.5 0.5) (angle z))))
                    (draws (make-random-polar-generator 1 2 0.5 0.5)))))
      (test-equal "clamp-real-number" '(5.0 10.0 7.5 1 3)
        (list (clamp-real-number 5.0 10.0 2.0) (clamp-real-number 5.0 10.0 11)
              (clamp-real-number 5.0 10.0 7.5) (clamp-real-number 1 3 -2) (clamp-real-number 1 3 3)))
      (test-equal "clamp-real-number, an interval of one" 4 (clamp-real-number 4 4 9)))))

(test-group "nonuniform distributions"
  (with-random-source (source-at 13 0)
    (lambda ()
      (test-equal "bernoulli" '(0 1) (filter-in '(0 1) (draws (make-bernoulli-generator 0.3))))
      (test-equal "bernoulli 0" '(0) (filter-in '(0 1) (draws (make-bernoulli-generator 0))))
      (test-equal "bernoulli 1" '(1) (filter-in '(0 1) (draws (make-bernoulli-generator 1))))
      (test-assert "binomial"
        (every-of (lambda (k) (and (exact-integer? k) (<= 0 k 20)))
                  (draws (make-binomial-generator 20 0.3))))
      (test-assert "binomial, rejection"
        (every-of (lambda (k) (and (exact-integer? k) (<= 0 k 1000)))
                  (draws (make-binomial-generator 1000 0.4))))
      (test-assert "binomial, p > 1/2"
        (every-of (lambda (k) (and (exact-integer? k) (<= 0 k 30)))
                  (draws (make-binomial-generator 30 0.9))))
      (test-equal "categorical" '(0 1 2)
        (filter-in '(0 1 2 3) (draws (make-categorical-generator (vector 1 2 3)))))
      ;; [truffle-scheme] A zero weight, never yielded, at either end too.
      (test-equal "categorical, zero weights" '(1 3)
        (filter-in '(0 1 2 3 4) (draws (make-categorical-generator (vector 0 1 0 2.5 0)))))
      (test-equal "categorical, one positive weight" '(2)
        (filter-in '(0 1 2 3) (draws (make-categorical-generator (vector 0 0 7 0)))))
      (test-assert "normal" (every-of (lambda (x) (and (real? x) (inexact? x)))
                                      (draws (make-normal-generator))))
      (test-assert "normal, a mean and deviation"
        (every-of real? (draws (make-normal-generator 10 0.5))))
      (test-assert "exponential" (every-of (lambda (x) (and (real? x) (> x 0)))
                                           (draws (make-exponential-generator 2))))
      (test-assert "geometric" (every-of (lambda (k) (and (exact-integer? k) (>= k 1)))
                                         (draws (make-geometric-generator 0.2))))
      (test-equal "geometric 1" '(1) (filter-in '(1 2) (draws (make-geometric-generator 1))))
      (test-assert "poisson, small" (every-of (lambda (k) (and (exact-integer? k) (>= k 0)))
                                              (draws (make-poisson-generator 3))))
      (test-assert "poisson, large" (every-of (lambda (k) (and (exact-integer? k) (>= k 0)))
                                              (draws (make-poisson-generator 300))))
      (test-assert "zipf" (every-of (lambda (k) (and (exact-integer? k) (<= 1 k 50)))
                                    (draws (make-zipf-generator 50))))
      (test-assert "zipf, s and q" (every-of (lambda (k) (and (exact-integer? k) (<= 1 k 50)))
                                             (draws (make-zipf-generator 50 2.5 0.5)))))))

(test-end "srfi-194-generators 2")
