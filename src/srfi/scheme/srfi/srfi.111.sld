;; SRFI 111, Boxes (design.md D21, "Boxes"; docs/srfi.md; plan.md M15-52): one Java value with
;; SRFI 195's multiple-value boxes (SBox, SrfiRecPrimitives), not the SRFI's sample, a record.
;; SRFI 195: "In a Scheme system supporting both SRFI 111 and this SRFI, the bindings that are
;; exported by both SRFIs have to be the same", so these are (srfi 195)'s, which take any number of
;; values. No #& syntax, which SRFI 111 declines, and no autoboxing, its optional section.
(define-library (srfi 111)
  (import (rename (only (r7rs %primitives)
                        %srfi-111-box %srfi-111-box? %srfi-111-unbox %srfi-111-set-box!)
                  (%srfi-111-box box)
                  (%srfi-111-box? box?)
                  (%srfi-111-unbox unbox)
                  (%srfi-111-set-box! set-box!)))
  (export box box? unbox set-box!))
