;; SRFI 194, Random data generators (design.md D21, "Random sources"; docs/srfi.md; plan.md
;; M15-35): the sample implementation, from the SRFI 194 repository's srfi/ (commit f2110d303dee),
;; under its MIT licence, in 194/194-impl.scm, 194/zipf-zri.scm and 194/sphere.scm, each keeping its
;; notice and saying what changed. Its generators draw from (srfi 27)'s sources: current-random-source
;; is a parameter whose initial value is (srfi 27)'s default-random-source, the context's own, and
;; with-random-source is R7RS's parameterize, which continuations re-enter as they do any. The
;; distributions are the sample's Scheme, closures over a source's procedures.
(define-library (srfi 194)
  (import (scheme base)
          (scheme case-lambda)
          (scheme inexact)
          (scheme complex)
          (only (srfi 133) vector-fold vector-every)
          (only (srfi 158) generator->string)
          (srfi 27))
  (export clamp-real-number
          current-random-source with-random-source
          make-random-integer-generator
          make-random-u1-generator
          make-random-u8-generator make-random-s8-generator
          make-random-u16-generator make-random-s16-generator
          make-random-u32-generator make-random-s32-generator
          make-random-u64-generator make-random-s64-generator
          make-random-boolean-generator
          make-random-char-generator
          make-random-string-generator
          make-random-real-generator
          make-random-rectangular-generator
          make-random-polar-generator
          make-bernoulli-generator
          make-binomial-generator
          make-categorical-generator
          make-normal-generator
          make-exponential-generator
          make-geometric-generator
          make-poisson-generator
          make-zipf-generator
          make-sphere-generator
          make-ellipsoid-generator
          make-ball-generator
          make-random-source-generator
          gsampling)
  (include "194/194-impl.scm" "194/zipf-zri.scm" "194/sphere.scm"))
