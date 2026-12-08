;; SRFI 27, Sources of Random Bits (design.md D21, "Random sources"; docs/srfi.md; plan.md M15-35):
;; Sebastian Egner's sample implementation, its generic part from the SRFI 27 repository
;; (reference/mrg32k3a.scm, commit a547c5508d64) in 27/mrg32k3a.scm, under the SRFI's MIT licence,
;; which keeps its notice and says what changed; over 27/core.scm, ours, the core generator, Pierre
;; L'Ecuyer's MRG32k3a, as Java primitives (SrfiNumPrimitives), and the record type of random
;; sources. default-random-source is a definition of this library, so each context that imports it
;; has its own, in the sample's initial state.
(define-library (srfi 27)
  (import (scheme base)
          (rename (only (r7rs %primitives)
                        %srfi-27-mrg32k3a-pack-state %srfi-27-mrg32k3a-random-state
                        %srfi-27-mrg32k3a-random-integer %srfi-27-mrg32k3a-random-real)
                  (%srfi-27-mrg32k3a-pack-state %mrg32k3a-pack-state)
                  (%srfi-27-mrg32k3a-random-state %mrg32k3a-random-state)
                  (%srfi-27-mrg32k3a-random-integer %mrg32k3a-random-integer)
                  (%srfi-27-mrg32k3a-random-real %mrg32k3a-random-real)))
  (export random-integer random-real default-random-source
          make-random-source random-source?
          random-source-state-ref random-source-state-set!
          random-source-randomize! random-source-pseudo-randomize!
          random-source-make-integers random-source-make-reals)
  (include "27/core.scm" "27/mrg32k3a.scm"))
