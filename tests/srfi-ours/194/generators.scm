;; SRFI 194's generators (plan.md M15-35; design.md D21, "Random sources"), beyond what the
;; repository's test checks: current-random-source and (srfi 27)'s per-context default source;
;; with-random-source and generators across continuations re-entered; make-random-source-generator's
;; sources; every generator's range, with the SRFI document's examples; the departures from the
;; sample (194/194-impl.scm's [truffle-scheme] notes); and the errors. Deterministic: the sources'
;; states are set, and no check is statistical.
(import (scheme base) (scheme complex) (scheme cxr) (scheme inexact) (srfi 27) (srfi 64) (srfi 158) (srfi 194))

(define (every-of pred lst)
  (or (null? lst) (and (pred (car lst)) (every-of pred (cdr lst)))))

(define (memv-pred pred lst)
  (and (pair? lst) (or (pred (car lst)) (memv-pred pred (cdr lst)))))

;; The members of wanted that occur in lst (memv), in wanted's order.
(define (filter-in wanted lst)
  (let loop ((wanted wanted) (acc '()))
    (cond ((null? wanted) (reverse acc))
          ((memv (car wanted) lst) (loop (cdr wanted) (cons (car wanted) acc)))
          (else (loop (cdr wanted) acc)))))

(define (filter-pred pred lst)
  (cond ((null? lst) '())
        ((pred (car lst)) (cons (car lst) (filter-pred pred (cdr lst))))
        (else (filter-pred pred (cdr lst)))))

(define (string-index s c)
  (let loop ((i 0))
    (and (< i (string-length s))
         (if (char=? c (string-ref s i)) i (loop (+ i 1))))))

(define (in-range? lo hi) (lambda (x) (and (<= lo x) (< x hi))))

(define (draws gen) (generator->list gen 2000))

;; A source in the state random-source-pseudo-randomize! gives it for i and j.
(define (source-at i j)
  (let ((s (make-random-source)))
    (random-source-pseudo-randomize! s i j)
    s))

;; Each point's norm, its coordinates divided by the axes'.
(define (norm v a)
  (let loop ((i 0) (sum 0.))
    (if (= i (vector-length v))
        (sqrt sum)
        (loop (+ i 1) (+ sum (square (/ (vector-ref v i) (vector-ref a i))))))))

(test-begin "srfi-194-generators")

(test-group "the current random source"
  ;; Before anything draws: the context's default source is in its initial state, so a generator
  ;; over it draws what one over a fresh source does.
  (test-equal "draws from the default source's initial state"
    (generator->list (with-random-source (make-random-source)
                       (lambda () (make-random-integer-generator 0 1000000)))
                     10)
    (generator->list (make-random-integer-generator 0 1000000) 10))
  (test-assert "is default-random-source" (eq? default-random-source (current-random-source)))
  (let ((s (make-random-source)))
    (test-assert "parameterize binds it" (parameterize ((current-random-source s))
                                           (eq? s (current-random-source))))
    (test-assert "with-random-source binds it"
      (with-random-source s (lambda () (eq? s (current-random-source)))))
    (test-assert "and unbinds it" (eq? default-random-source (current-random-source))))
  (test-equal "with-random-source returns the thunk's values" '(1 2)
    (call-with-values (lambda () (with-random-source (make-random-source) (lambda () (values 1 2))))
      list))
  (test-equal "a generator draws from the source current when it was made"
    (let ((rand (random-source-make-integers (source-at 9 0))))
      (list (rand 1000) (rand 1000) (rand 1000) (rand 1000) (rand 1000)))
    (let ((g (with-random-source (source-at 9 0) (lambda () (make-random-integer-generator 0 1000)))))
      (generator->list g 5)))
  ;; "The behavior of existing generators is not affected by changes to this parameter."
  (let* ((a (source-at 1 0))
         (g (with-random-source a (lambda () (make-random-real-generator 0. 1.))))
         (expected (generator->list
                    (with-random-source (source-at 1 0)
                                        (lambda () (make-random-real-generator 0. 1.)))
                    4)))
    (test-equal "nor by the parameter's later values" expected
      (list (g)
            (with-random-source (source-at 2 0) g)
            (parameterize ((current-random-source (source-at 3 0))) (g))
            (g)))))

(test-group "continuations"
  ;; Re-entering with-random-source's thunk binds the source again, and leaving it unbinds it,
  ;; however often (R7RS parameterize, which a continuation's resume reinstalls).
  (let* ((s (make-random-source))
         (k #f)
         (inside '())
         (outside '()))
    (with-random-source s
      (lambda ()
        (call/cc (lambda (c) (set! k c)))
        (set! inside (cons (eq? s (current-random-source)) inside))))
    (set! outside (cons (eq? default-random-source (current-random-source)) outside))
    (if (< (length outside) 3) (k #f))
    (test-equal "inside on each entry" '(#t #t #t) inside)
    (test-equal "outside after each exit" '(#t #t #t) outside))
  ;; A generator is a closure over its source's procedures, which close over the source's state,
  ;; a heap object: a continuation captured between two draws and resumed draws the next values,
  ;; not again the ones drawn after the capture.
  (let* ((g (with-random-source (source-at 4 0) (lambda () (make-random-integer-generator 0 1000000))))
         (expected (generator->list
                    (with-random-source (source-at 4 0)
                                        (lambda () (make-random-integer-generator 0 1000000)))
                    5))
         (drawn '())
         (k #f))
    (set! drawn (cons (g) drawn))
    (call/cc (lambda (c) (set! k c)))
    (set! drawn (cons (g) drawn))
    (if (< (length drawn) 5) (k #f))
    (test-equal "a re-entered draw draws on" expected (reverse drawn)))
  ;; The normal generator keeps the second of each pair it computes: a re-entered draw gets it.
  (let* ((g (with-random-source (source-at 5 0) (lambda () (make-normal-generator))))
         (expected (generator->list
                    (with-random-source (source-at 5 0) (lambda () (make-normal-generator)))
                    4))
         (drawn '())
         (k #f))
    (call/cc (lambda (c) (set! k c)))
    (set! drawn (cons (g) drawn))
    (if (< (length drawn) 4) (k #f))
    (test-equal "the normal generator's pairs" expected (reverse drawn))))

(test-group "make-random-source-generator"
  ;; "Each invocation ... returns a new random source created by calling make-random-source ...
  ;; passed to random-source-pseudo-randomize! with i, and successive integers j (starting with 0)."
  (let ((sources (generator->list (make-random-source-generator 7) 3)))
    (test-assert "random sources" (every-of random-source? sources))
    (test-assert "distinct objects" (not (or (eq? (car sources) (cadr sources))
                                             (eq? (cadr sources) (caddr sources)))))
    (test-equal "pseudo-randomized with 7 and j"
      (map (lambda (j) (random-source-state-ref (source-at 7 j))) '(0 1 2))
      (map random-source-state-ref sources)))
  (test-equal "two generators of the same i alike"
    (map random-source-state-ref (generator->list (make-random-source-generator 0) 2))
    (map random-source-state-ref (generator->list (make-random-source-generator 0) 2)))
  (test-error "a negative i" (make-random-source-generator -1))
  (test-error "an inexact i" (make-random-source-generator 1.0)))

(test-group "uniform integers"
  (with-random-source (source-at 10 0)
    (lambda ()
      ;; The document's die roller.
      (let ((die (make-random-integer-generator 1 7)))
        (test-assert "a die" (every-of (in-range? 1 7) (draws die)))
        (test-equal "every face" '(1 2 3 4 5 6)
          (filter-in '(1 2 3 4 5 6) (draws die))))
      (test-assert "exact" (every-of exact-integer? (draws (make-random-integer-generator -5 5))))
      (test-assert "a bignum range"
        (every-of (in-range? (expt 10 30) (+ (expt 10 30) (expt 2 70)))
                  (draws (make-random-integer-generator (expt 10 30) (+ (expt 10 30) (expt 2 70))))))
      (for-each
       (lambda (spec)
         (let ((name (car spec)) (make (cadr spec)) (lo (caddr spec)) (hi (cadddr spec)))
           (let ((xs (draws (make))))
             (test-assert name (every-of (in-range? lo hi) xs))
             (test-assert (string-append name ": both halves")
               (and (memv-pred (lambda (x) (< x (/ (+ lo hi) 2))) xs)
                    (memv-pred (lambda (x) (>= x (/ (+ lo hi) 2))) xs))))))
       (list (list "u1" make-random-u1-generator 0 2)
             (list "u8" make-random-u8-generator 0 256)
             (list "s8" make-random-s8-generator -128 128)
             (list "u16" make-random-u16-generator 0 65536)
             (list "s16" make-random-s16-generator -32768 32768)
             (list "u32" make-random-u32-generator 0 (expt 2 32))
             (list "s32" make-random-s32-generator (- (expt 2 31)) (expt 2 31))
             (list "u64" make-random-u64-generator 0 (expt 2 64))
             (list "s64" make-random-s64-generator (- (expt 2 63)) (expt 2 63)))))))

(test-group "booleans, characters and strings"
  (with-random-source (source-at 11 0)
    (lambda ()
      (test-equal "booleans" '(#f #t)
        (let ((bools (draws (make-random-boolean-generator))))
          (if (every-of boolean? bools)
              (filter-pred (lambda (b) (memq b bools)) '(#f #t))
              'not-booleans)))
      ;; The document's alphanumerics.
      (let* ((alphanumerics "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
             (chars (draws (make-random-char-generator alphanumerics))))
        (test-assert "alphanumeric characters"
          (every-of (lambda (c) (and (char? c) (string-index alphanumerics c))) chars))
        (test-equal "each of them" (string->list alphanumerics)
          (filter-in (string->list alphanumerics) chars)))
      (test-equal "a weighted string's characters" '(#\a #\b)
        (filter-in '(#\a #\b #\c) (draws (make-random-char-generator "aab"))))
      (let ((strings (draws (make-random-string-generator 5 "xy"))))
        (test-assert "strings shorter than k, of the string's characters"
          (every-of (lambda (s)
                      (and (string? s) (< (string-length s) 5)
                           (every-of (lambda (c) (memv c '(#\x #\y))) (string->list s))))
                    strings))
        (test-equal "every length below k" '(0 1 2 3 4)
          (filter-in '(0 1 2 3 4 5) (map string-length strings)))))))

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

(test-end "srfi-194-generators")
