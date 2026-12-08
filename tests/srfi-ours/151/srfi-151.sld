;; The library SRFI 151's own test, tests/srfi/151/srfi-151/chibi-test.scm, imports, by its sample
;; implementation's name, (srfi-151): (srfi 151), as it is. And current-test-verbosity, which the
;; test sets, (current-test-verbosity #f), and which chibi's (chibi test) has but tests/lib's shim
;; doesn't: read and set, and nothing else, as the shim reports every test as a line whatever it is.
(define-library (srfi-151)
  (import (scheme base) (scheme case-lambda) (srfi 151))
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
  (export current-test-verbosity)
  (begin
    (define verbosity #f)
    (define current-test-verbosity
      (case-lambda
        (() verbosity)
        ((v) (set! verbosity v))))))
