;; SRFI 151, Bitwise Operations (docs/srfi.md; plan.md M15-31): on exact integers as two's
;; complement bit strings. Its core operations are Java primitives (SrfiNumPrimitives), each with a
;; fixnum specialization and BigInteger behind a boundary: bitwise-not, -and, -ior and -xor,
;; arithmetic-shift, bit-count, integer-length, bitwise-if, bit-set?, copy-bit, first-set-bit and
;; bit-field. The rest is the sample implementation's Scheme over them, from the SRFI 151
;; repository's srfi-151/ (commit 6eb63d8d9da6), in 151/bitwise-33.scm (Olin Shivers's, public
;; domain), 151/bitwise-60.scm (Aubrey Jaffer's, SLIB's licence) and 151/bitwise-other.scm (John
;; Cowan's, MIT), each keeping its notice and saying what changed. This file is ours: the sample's
;; srfi-151.sld chose the core operations by implementation, and its else clause, bitwise-core.scm,
;; computed them with R4RS arithmetic on 4-bit digits.
(define-library (srfi 151)
  (import (scheme base)
          (scheme case-lambda)
          (rename (only (r7rs %primitives)
                        %srfi-151-bitwise-not %srfi-151-bitwise-and %srfi-151-bitwise-ior
                        %srfi-151-bitwise-xor %srfi-151-arithmetic-shift %srfi-151-bit-count
                        %srfi-151-integer-length %srfi-151-bitwise-if %srfi-151-bit-set?
                        %srfi-151-copy-bit %srfi-151-first-set-bit %srfi-151-bit-field)
                  (%srfi-151-bitwise-not bitwise-not)
                  (%srfi-151-bitwise-and bitwise-and)
                  (%srfi-151-bitwise-ior bitwise-ior)
                  (%srfi-151-bitwise-xor bitwise-xor)
                  (%srfi-151-arithmetic-shift arithmetic-shift)
                  (%srfi-151-bit-count bit-count)
                  (%srfi-151-integer-length integer-length)
                  (%srfi-151-bitwise-if bitwise-if)
                  (%srfi-151-bit-set? bit-set?)
                  (%srfi-151-copy-bit copy-bit)
                  (%srfi-151-first-set-bit first-set-bit)
                  (%srfi-151-bit-field bit-field)))
  (export bitwise-not bitwise-and bitwise-ior bitwise-xor bitwise-eqv
          bitwise-nand bitwise-nor bitwise-andc1 bitwise-andc2
          bitwise-orc1 bitwise-orc2)
  (export arithmetic-shift bit-count integer-length bitwise-if
          bit-set? copy-bit bit-swap any-bit-set? every-bit-set? first-set-bit)
  (export bit-field bit-field-any? bit-field-every? bit-field-clear bit-field-set
          bit-field-replace bit-field-replace-same
          bit-field-rotate bit-field-reverse)
  (export bits->list list->bits bits->vector vector->bits bits
          bitwise-fold bitwise-for-each bitwise-unfold make-bitwise-generator)
  (include "151/bitwise-33.scm" "151/bitwise-60.scm" "151/bitwise-other.scm"))
