;; SRFI 195, Multiple-value boxes (design.md D21, "Boxes"; docs/srfi.md; plan.md M15-52): SRFI
;; 111's boxes, one Java value (SBox, SrfiRecPrimitives), whose box, box?, unbox and set-box! are
;; (srfi 111)'s, as SRFI 195 asks; not the SRFI's sample, a record over a list of the values. A
;; box's number of values never changes: set-box! with another number raises an error, which SRFI
;; 195 makes it ("set-box! does not allocate memory").
(define-library (srfi 195)
  (import (srfi 111)
          (rename (only (r7rs %primitives)
                        %srfi-195-box-arity %srfi-195-unbox-value %srfi-195-set-box-value!)
                  (%srfi-195-box-arity box-arity)
                  (%srfi-195-unbox-value unbox-value)
                  (%srfi-195-set-box-value! set-box-value!)))
  (export box box? unbox set-box! box-arity unbox-value set-box-value!))
