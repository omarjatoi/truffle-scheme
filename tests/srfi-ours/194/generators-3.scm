;; The last of generators.scm's tests (its header says what they are), a program of its own as
;; the whole took more than a minute compiled at once on the executors.
(import (scheme base) (scheme complex) (scheme cxr) (scheme inexact) (srfi 27) (srfi 64) (srfi 158) (srfi 194))

(include "generators-helpers.scm")

(test-begin "srfi-194-generators 3")

(test-group "spheres, ellipsoids and balls"
  (with-random-source (source-at 14 0)
    (lambda ()
      (test-assert "a 2-sphere's points: 3 coordinates, unit length"
        (every-of (lambda (v) (and (= 3 (vector-length v)) (< (abs (- 1 (norm v #(1 1 1)))) 1e-12)))
                  (generator->list (make-sphere-generator 2) 200)))
      (test-assert "an ellipsoid's points"
        (every-of (lambda (v) (and (= 3 (vector-length v)) (< (abs (- 1 (norm v #(1 2 3)))) 1e-12)))
                  (generator->list (make-ellipsoid-generator #(1 2 3)) 200)))
      (test-assert "a ball's points"
        (every-of (lambda (v) (and (= 4 (vector-length v)) (<= (norm v #(1 1 1 1)) 1)))
                  (generator->list (make-ball-generator 4) 200)))
      (test-assert "an ellipsoidal ball's points"
        (every-of (lambda (v) (and (= 2 (vector-length v)) (<= (norm v #(3 1/2)) 1)))
                  (generator->list (make-ball-generator #(3 1/2)) 200))))))

(test-group "gsampling"
  (with-random-source (source-at 15 0)
    (lambda ()
      (test-equal "no generators" '() (generator->list (gsampling)))
      (test-equal "exhausted ones" '(1 1 1) (generator->list (gsampling (generator) (generator 1 1 1))))
      (let ((xs (generator->list (gsampling (generator 1 2 3) (generator 'a 'b)))))
        (test-equal "each generator's values, in order"
          '((1 2 3) (a b))
          (list (filter-pred number? xs) (filter-pred symbol? xs)))))))

;; The errors: where SRFI 194 says "it is an error", and the sample's own checks.
(test-group "errors"
  (test-error "integer: an inexact bound" (make-random-integer-generator 0 10.0))
  (test-error "integer: an empty interval" (make-random-integer-generator 3 3))
  (test-error "real: an empty interval" (make-random-real-generator 2 1))
  (test-error "rectangular: an empty interval" (make-random-rectangular-generator 0 1 1 0))
  (test-error "polar: an empty magnitude interval" (make-random-polar-generator 2 1))
  (test-error "polar: an empty angle interval" (make-random-polar-generator 1 2 1 0))
  (test-error "char: an empty string" (make-random-char-generator ""))
  (test-error "string: an empty string" (make-random-string-generator 3 ""))
  (test-error "clamp: an empty interval" (clamp-real-number 2 1 0))
  (test-error "categorical: a negative weight" (make-categorical-generator (vector 1 -1)))
  (test-error "categorical: a zero sum" (make-categorical-generator (vector 0 0)))
  ;; The sample's.
  (test-error "with-random-source: not a source" (with-random-source 1 (lambda () 1)))
  (test-error "real: an infinite bound" (make-random-real-generator 0 +inf.0))
  (test-error "polar: a negative magnitude" (make-random-polar-generator -1 1))
  (test-error "bernoulli: p > 1" (make-bernoulli-generator 1.5))
  (test-error "categorical: no weights" (make-categorical-generator (vector)))
  (test-error "exponential: a zero mean" (make-exponential-generator 0))
  (test-error "geometric: p = 0" (make-geometric-generator 0))
  (test-error "poisson: L = 0" (make-poisson-generator 0))
  (test-error "sphere: n = 0" (make-sphere-generator 0))
  (test-error "ellipsoid: a zero axis" (make-ellipsoid-generator #(1 0)))
  (test-error "ball: neither a vector nor an integer" (make-ball-generator 'x)))

(test-end "srfi-194-generators 3")
