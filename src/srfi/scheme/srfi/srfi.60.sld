;; SRFI 60, Integers as Bits (docs/srfi.md; plan.md M15-31): superseded by SRFI 151 (design.md
;; D21), so this library re-exports (srfi 151)'s procedures under SRFI 60's names, each the same
;; binding under both (logand is bitwise-and; copy-bit-field is bit-field-replace, rotate-bit-field
;; bit-field-rotate, reverse-bit-field bit-field-reverse, log2-binary-factors first-set-bit), and
;; defines the three whose results differ: SRFI 60's integer->list, list->integer and
;; booleans->integer take a list's first boolean as the most significant bit, as SLIB's sample
;; does, where SRFI 151's bits->list, list->bits and bits take it as bit 0 (SRFI 151, "Bit
;; processing order"). Ours, over (srfi 151).
(define-library (srfi 60)
  (import (scheme base)
          (scheme case-lambda)
          (srfi 151))
  (export (rename bitwise-and logand) bitwise-and
          (rename bitwise-ior logior) bitwise-ior
          (rename bitwise-xor logxor) bitwise-xor
          (rename bitwise-not lognot) bitwise-not
          bitwise-if (rename bitwise-if bitwise-merge)
          (rename any-bit-set? logtest) (rename any-bit-set? any-bits-set?)
          (rename bit-count logcount) bit-count
          integer-length
          (rename first-set-bit log2-binary-factors) first-set-bit
          (rename bit-set? logbit?) bit-set?
          copy-bit
          bit-field
          (rename bit-field-replace copy-bit-field)
          (rename arithmetic-shift ash) arithmetic-shift
          (rename bit-field-rotate rotate-bit-field)
          (rename bit-field-reverse reverse-bit-field)
          integer->list list->integer booleans->integer)
  (begin
    ;; The len booleans of the bits of k from bit len - 1 down to bit 0; len defaults to
    ;; (integer-length k), and a negative k without it gives the empty list, as SLIB's sample.
    (define integer->list
      (case-lambda
        ((k) (reverse (bits->list k)))
        ((k len) (reverse (bits->list k len)))))

    ;; The integer whose bits are the list's booleans, its last element bit 0.
    (define (list->integer bools)
      (list->bits (reverse bools)))

    (define (booleans->integer . bools)
      (list->integer bools))))
